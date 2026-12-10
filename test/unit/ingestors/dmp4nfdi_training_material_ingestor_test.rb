require 'test_helper'
require 'stringio'

class Dmp4nfdiTrainingMaterialIngestorTest < ActiveSupport::TestCase
  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
  end

  teardown do
    reset_timezone
  end

  test 'parses DMP4NFDI training material cards' do
    ingestor = Ingestors::Dmp4nfdiTrainingMaterialIngestor.new

    html = <<~HTML
      <html>
        <body>
          <article class="article-style">
            <h2>DMP4NFDI Training Materials &amp; Guides</h2>
            <p>Training resources on Data Management Plans (DMPs) and RDMO</p>
            <div class="dmp4nfdi-material-card-grid">
              <h3><a href="https://doi.org/10.5281/zenodo.15771036" target="_blank">DMP4NFDI Train-the-Trainer Concept on Data Management Plans and RDMO</a></h3>
              <div class="material-types-badges"><span class="material-type-badge">Training concept</span></div>
              <p class="material-description">The DMP4NFDI basic service developed a modular Train-the-Trainer Concept on Data Management Plans and RDMO. See the <a href="https://doi.org/10.5281/zenodo.5773203">related resource</a>.</p>

              <h3><a href="https://example.org/broken">Broken material</a></h3>
              <div class="material-types-badges"><span class="material-type-badge">Guideline</span></div>
            </div>

            <h3>FAIRagro</h3>
            <div class="fairagro-material-card-grid">
              <h3><a href="https://doi.org/10.4126/FRL01-006527953" target="_blank">Research Data Management for Agrosystem Sciences - Modular Training Material for Reuse</a></h3>
              <div class="material-types-badges"><span class="material-type-badge">OER</span></div>
              <p class="material-description">An extensive Open Educational Resource (OER) comprising training materials designed to help plan, create and conduct training events.</p>
            </div>
          </article>
        </body>
      </html>
    HTML

    page_url = 'https://dmp.services.base4nfdi.de/docs/training-material/'
    record_url = 'https://zenodo.org/api/records/15771036'
    record = {
      doi: '10.5281/zenodo.15771036',
      metadata: {
        license: { id: 'cc-zero' },
        publication_date: '2025-06-30',
        version: '1.2',
        keywords: ['Training Concept', 'RDMO'] + Array.new(20) { |i| "Keyword #{i}" },
        creators: [{ name: 'Example, Author', orcid: 'https://orcid.org/0000-0002-1825-0097' }],
        contributors: [{ name: 'Example Contributor' }]
      }
    }
    responses = { page_url => html, record_url => record.to_json }
    requested_urls = []
    ingestor.stub(:open_url, lambda { |url, **|
      requested_urls << url
      StringIO.new(responses.fetch(url))
    }) do
      ingestor.read(page_url)
    end

    assert_equal [page_url, record_url], requested_urls
    assert_equal 2, ingestor.materials.length

    concept = ingestor.materials.find { |material| material.url == 'https://doi.org/10.5281/zenodo.15771036' }
    refute_nil concept
    assert_equal 'DMP4NFDI Train-the-Trainer Concept on Data Management Plans and RDMO', concept.title
    assert_includes concept.description, 'modular Train-the-Trainer Concept'
    assert_equal '10.5281/zenodo.15771036', concept.doi
    assert_equal ['lesson-plan'], concept.resource_type
    assert_equal ['DMP4NFDI', 'Training concept', 'RDMO'], concept.keywords.first(3)
    assert_equal 20, concept.keywords.size
    assert_equal 'CC0-1.0', concept.licence
    assert_equal Date.new(2025, 6, 30), concept.date_published
    assert_equal '1.2', concept.version
    assert_equal [{ name: 'Example, Author', orcid: '0000-0002-1825-0097' }], concept.authors
    assert_equal [{ name: 'Example Contributor' }], concept.contributors

    oer = ingestor.materials.find { |material| material.url == 'https://doi.org/10.4126/FRL01-006527953' }
    refute_nil oer
    assert_equal ['other'], oer.resource_type
    assert_equal 'OER', oer.other_types
    assert_includes oer.keywords, 'FAIRagro'

    assert_includes ingestor.messages, 'Skipping DMP4NFDI training material due to missing required fields (title/url/description)'
  end

  test 'still ingests the curated material when Zenodo is unavailable' do
    page_url = 'https://dmp.services.base4nfdi.de/docs/training-material/'
    record_url = 'https://zenodo.org/api/records/17780963'
    html = <<~HTML
      <article class="article-style">
        <h2>DMP4NFDI Training Materials &amp; Guides</h2>
        <div class="dmp4nfdi-material-card-grid">
          <h3><a href="https://zenodo.org/records/17780963">RDMO Workshop for Editors</a></h3>
          <div class="material-types-badges"><span class="material-type-badge">Workshop slides</span></div>
          <p class="material-description">Training materials for RDMO editors.</p>
        </div>
      </article>
    HTML
    stub_request(:get, page_url).to_return(body: html)
    stub_request(:get, record_url).to_return(status: 503)

    ingestor = Ingestors::Dmp4nfdiTrainingMaterialIngestor.new
    ingestor.read(page_url)

    assert_equal 1, ingestor.materials.length
    material = ingestor.materials.first
    assert_equal 'https://zenodo.org/records/17780963', material.url
    assert_equal 'RDMO Workshop for Editors', material.title
    assert_equal ['presentation'], material.resource_type
    assert_nil material.date_published
    assert(ingestor.messages.any? { |message| message.include?(record_url) && message.include?('503') })
  end

  test 'ingests materials from the live DMP4NFDI training page' do
    ingestor = Ingestors::Dmp4nfdiTrainingMaterialIngestor.new
    source = @content_provider.sources.build(
      url: 'https://dmp.services.base4nfdi.de/docs/training-material/',
      method: 'dmp4nfdi_training_material',
      enabled: true
    )

    with_net_connection do
      ingestor.read(source.url)
    end

    assert_operator ingestor.materials.length, :>, 0
    assert(ingestor.materials.all? { |material| material.title.present? && material.url.present? && material.description.present? })

    known_title = 'DMP4NFDI Train-the-Trainer Concept on Data Management Plans and RDMO'
    known_url = 'https://doi.org/10.5281/zenodo.15771036'
    known = ingestor.materials.find { |material| material.title == known_title && material.url == known_url }
    refute_nil known

    assert_equal known_title, known.title
    assert_equal known_url, known.url
    assert_includes known.description, 'modular Train-the-Trainer Concept'
    assert_equal '10.5281/zenodo.15771036', known.doi
    assert_includes known.resource_type, 'lesson-plan'

    before_count = Material.count
    ingestor.write(@user, @content_provider)
    assert_equal 0, ingestor.stats[:materials][:rejected]
    assert_operator Material.count - before_count, :>, 0

    persisted = Material.find_by(title: known_title, url: known_url)
    refute_nil persisted
    assert_includes persisted.description, 'modular Train-the-Trainer Concept'
    assert_equal '10.5281/zenodo.15771036', persisted.doi
    assert_equal Date.new(2025, 6, 30), persisted.date_published
    assert_equal 'CC-BY-4.0', persisted.licence
    assert(persisted.authors.any? { |author| author.orcid.present? })
  end
end
