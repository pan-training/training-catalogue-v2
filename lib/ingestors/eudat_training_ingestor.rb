# frozen_string_literal: true

require 'nokogiri'
require 'open-uri'

module Ingestors
  class EudatTrainingIngestor < Ingestor
    ROOT_URL = 'https://eudat.eu'
    LANDING_PATH = '/eudat-training'
    GITHUB_RAW_BASE = 'https://raw.githubusercontent.com'
    GITHUB_BLOB_BASE = 'https://github.com'

    GITHUB_REPOS = [
      {
        owner: 'EUDAT-Training',
        repo: 'B2SHARE-Training',
        label: 'B2SHARE Training',
        url: 'https://github.com/EUDAT-Training/B2SHARE-Training'
      },
      {
        owner: 'EUDAT-Training',
        repo: 'B2SAFE-B2STAGE-Training',
        label: 'B2SAFE/B2STAGE Training',
        url: 'https://github.com/EUDAT-Training/B2SAFE-B2STAGE-Training'
      },
      {
        owner: 'EUDAT-Training',
        repo: 'B2FIND-Training',
        label: 'B2FIND Training',
        url: 'https://github.com/EUDAT-Training/B2FIND-Training'
      }
    ].freeze

    SKIP_FILENAMES = %w[LICENSE LICENSE.md CREDITS.md credits.md README.md .gitignore].freeze
    KEYWORD_RULES = [
      [/\bb2share\b/i, 'B2SHARE'],
      [/\bb2safe\b/i, 'B2SAFE'],
      [/\bb2stage\b/i, 'B2STAGE'],
      [/\bb2find\b/i, 'B2FIND'],
      [/\bb2access\b/i, 'B2ACCESS'],
      [/\bb2drop\b/i, 'B2DROP'],
      [/\bb2service\b/i, 'B2SERVICE'],
      [/\bb2handle\b/i, 'B2HANDLE'],
      [/\birods\b/i, 'iRODS'],
      [/\bmetadata\b/i, 'metadata'],
      [/\bpersistent identifiers?\b|\bpid(s)?\b/i, 'persistent identifiers'],
      [/\boai-pmh\b|\boaipmh\b/i, 'OAI-PMH'],
      [/\bckan\b/i, 'CKAN'],
      [/\bapi\b/i, 'API'],
      [/\bdeployment\b|\bdeploy\b/i, 'deployment'],
      [/\binstall(ation|ing)?\b|\bsetup\b/i, 'installation'],
      [/\bconfig(uration|ure)?\b/i, 'configuration'],
      [/\bauthentication\b/i, 'authentication'],
      [/\bauthorization\b/i, 'authorization'],
      [/\bsearch\b|\bbrowse\b/i, 'search'],
      [/\btransfer\b|\bupload\b|\bdownload\b/i, 'transfer'],
      [/\brepository\b|\brepositories\b/i, 'repository'],
      [/\bdata\s+management\b/i, 'data management'],
      [/\bfair\b/i, 'FAIR']
    ].freeze

    def self.config
      {
        key: 'eudat_training',
        title: 'EUDAT Training',
        category: :materials,
        user_agent: 'TeSS Bot'
      }
    end

    def read(url = nil)
      page_url = url.presence || "#{ROOT_URL}#{LANDING_PATH}"

      begin
        process_site(page_url)
      rescue StandardError => e
        @messages << "#{self.class.name} failed with: #{e.message}"
      end

      nil
    end

    private

    def process_site(url)
      landing_doc = fetch_document(url)

      extract_module_urls(landing_doc).each do |module_url|
        module_doc = fetch_document(module_url)
        process_module_page(module_doc, module_url)
      rescue StandardError => e
        @messages << "Failed to parse EUDAT training page #{module_url}: #{e.message}"
      end

      ingest_github_training_materials
    end

    def fetch_document(url)
      Nokogiri::HTML5.parse(open_url(url, raise: true))
    end

    def extract_module_urls(doc)
      doc.css('table a[href]')
         .map { |link| absolute_url(link['href']) }
         .compact
         .select { |url| internal_eudat_url?(url) }
         .uniq
    end

    def process_module_page(doc, page_url)
      doc.css('table tr').each do |row|
        material = build_material(row, page_url)
        add_material(material) if material
      rescue StandardError => e
        @messages << "Failed to parse EUDAT training row on #{page_url}: #{e.message}"
      end
    end

    def build_material(row, _page_url)
      return nil unless presentation_row?(row)

      title = row.at_css('strong, h3')&.text&.squish
      url = presentation_url(row)
      description = presentation_description(row, title)

      if title.blank? || url.blank? || description.blank?
        @messages << 'Skipping EUDAT training presentation due to missing required fields (title/url/description)'
        return nil
      end

      OpenStruct.new(
        title:,
        url:,
        description: normalize_text(description),
        resource_type: [detect_content_type(title:, description:, url:)],
        difficulty_level: detect_difficulty_level(title:, description:),
        keywords: extract_keywords(title:, description:)
      )
    end

    def presentation_row?(row)
      row.at_css('iframe') || row.text.match?(/click here to download the presentation|view on slideshare/i)
    end

    def presentation_url(row)
      row.css('a[href]')
         .map { |link| absolute_url(link['href']) }
         .compact
         .find { |url| url.match?(/slideshare\.net|b2drop\.eudat\.eu/i) }
    end

    def presentation_description(row, title)
      paragraphs = row.css('p').map { |paragraph| normalize_text(paragraph.text) }
      paragraphs.reject!(&:blank?)
      paragraphs.reject! { |text| text.casecmp(title.to_s).zero? }
      paragraphs.reject! { |text| text.match?(/click here to download the presentation/i) }
      paragraphs.join(' ').strip
    end

    def ingest_github_training_materials
      github_repo_specs.each do |repo_spec|
        discover_github_training_files(repo_spec).each do |file_path|
          material = build_github_material(repo_spec, file_path)
          add_material(material) if material
        rescue StandardError => e
          @messages << "Failed to parse EUDAT GitHub training file #{repo_spec[:repo]}/#{file_path}: #{e.message}"
        end
      end
    end

    def build_github_material(repo_spec, file_path)
      raw_url = github_raw_url(repo_spec, file_path)
      blob_url = github_blob_url(repo_spec, file_path)
      content = open_url(raw_url, raise: true).read

      title = extract_markdown_title(content, repo_spec[:label], file_path)
      description = extract_markdown_description(content)

      if title.blank? || description.blank?
        @messages << "Skipping EUDAT GitHub training file due to missing required fields (title/url/description): #{blob_url}"
        return nil
      end

      OpenStruct.new(
        title: normalize_text(title),
        url: blob_url,
        description: normalize_text(description),
        resource_type: [detect_content_type(title:, description:, url: blob_url, file_path:)],
        difficulty_level: detect_difficulty_level(title:, description:, file_path:),
        keywords: extract_keywords(title:, description:, file_path:)
      )
    end

    def discover_github_training_files(repo_spec)
      root_doc = fetch_document(repo_spec[:url])
      discovered = Set.new
      queue = [repo_spec[:url]]
      seen_pages = Set.new

      until queue.empty?
        page_url = queue.shift
        next if seen_pages.include?(page_url)

        seen_pages << page_url
        doc = page_url == repo_spec[:url] ? root_doc : fetch_document(page_url)

        doc.css('a[href]').each do |link|
          href = link['href']
          next if href.blank?

          absolute = absolute_url(href, GITHUB_BLOB_BASE)
          uri = URI.parse(absolute)
          path = uri.path

          if github_tree_page?(uri, repo_spec)
            queue << absolute
          elsif github_markdown_file?(uri, repo_spec)
            discovered << path.sub(%r{\A/#{repo_spec[:owner]}/#{repo_spec[:repo]}/blob/master/}, '')
          end
        rescue URI::InvalidURIError
          next
        end
      end

      discovered.reject { |file_path| skip_github_file?(file_path) }.sort
    end

    def absolute_url(url, base = ROOT_URL)
      return nil if url.blank?

      URI.join(base, url).to_s
    rescue URI::InvalidURIError
      url
    end

    def internal_eudat_url?(url)
      uri = URI.parse(url)
      uri.host&.downcase&.end_with?('eudat.eu')
    rescue URI::InvalidURIError
      false
    end

    def github_org_url?(url)
      uri = URI.parse(url)
      uri.host == 'github.com' && uri.path == '/EUDAT-Training'
    rescue URI::InvalidURIError
      false
    end

    def normalize_text(text)
      text.to_s.gsub(/\s+/, ' ').strip
    end

    def github_repo_specs
      GITHUB_REPOS
    end

    def github_raw_url(repo_spec, file_path)
      [GITHUB_RAW_BASE, repo_spec[:owner], repo_spec[:repo], 'master', file_path].join('/')
    end

    def github_blob_url(repo_spec, file_path)
      [GITHUB_BLOB_BASE, repo_spec[:owner], repo_spec[:repo], 'blob', 'master', file_path].join('/')
    end

    def github_tree_page?(uri, repo_spec)
      uri.host == 'github.com' && uri.path.start_with?("/#{repo_spec[:owner]}/#{repo_spec[:repo]}/tree/master")
    end

    def github_markdown_file?(uri, repo_spec)
      uri.host == 'github.com' && uri.path.start_with?("/#{repo_spec[:owner]}/#{repo_spec[:repo]}/blob/master/") && uri.path.end_with?('.md')
    end

    def skip_github_file?(file_path)
      basename = File.basename(file_path)
      SKIP_FILENAMES.include?(basename) || basename == '.env'
    end

    def extract_markdown_title(content, repo_label, file_path)
      heading = content.each_line.map(&:strip).find { |line| line.start_with?('#') }
      heading = heading.sub(/\A#+\s*/, '') if heading
      heading = File.basename(file_path, File.extname(file_path)).tr('_', ' ').tr('.', ' ') if heading.blank?

      normalize_text("#{repo_label} - #{heading}")
    end

    def extract_markdown_description(content)
      paragraphs = []
      current = []
      lines = content.each_line.map(&:rstrip)

      lines.each do |line|
        next if line.blank? && current.empty?
        next if line.start_with?('---') && paragraphs.empty?
        next if line.start_with?('#') && paragraphs.empty?

        if line.blank?
          if current.any?
            paragraphs << normalize_text(current.join(' '))
            current = []
          end
          next
        end

        next if line.start_with?('```')

        current << line
      end

      paragraphs << normalize_text(current.join(' ')) if current.any?
      paragraphs.find { |paragraph| paragraph.present? && paragraph.length > 10 }.to_s
    end

    def detect_content_type(title:, description:, url:, file_path: nil)
      text = [title, description, file_path].compact.join(' ').downcase

      return 'presentation' if url.to_s.match?(/slideshare\.net|b2drop\.eudat\.eu/i) || text.include?('presentation')
      return 'guide' if text.match?(/\b(guide|reference|schema|manual|troubleshooting)\b/)
      return 'tutorial' if text.match?(/\b(tutorial|hands-on|handson|demo|using|install|setup|configuration|workflow)\b/)

      'module'
    end

    def detect_difficulty_level(title:, description:, file_path: nil)
      text = [title, description, file_path].compact.join(' ').downcase

      return 'advanced' if text.match?(/\b(admin|advanced|troubleshooting|configuration|deploy|installation|install|setup)\b/)
      return 'intermediate' if text.match?(/\b(hands-on|handson|demo|using|workflow|search|map|harvest|versioning|api)\b/)
      return 'beginner' if text.match?(/\b(introduction|intro|getting started|overview|basics)\b/)

      'notspecified'
    end

    def extract_keywords(title:, description:, file_path: nil)
      text = [title, description, file_path].compact.join(' ')
      keywords = []

      KEYWORD_RULES.each do |regex, keyword|
        keywords << keyword if text.match?(regex)
      end

      keywords.uniq
    end
  end
end
