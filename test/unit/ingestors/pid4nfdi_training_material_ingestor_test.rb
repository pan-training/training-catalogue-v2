require 'test_helper'
require 'stringio'

class Pid4nfdiTrainingMaterialIngestorTest < ActiveSupport::TestCase
  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
  end

  teardown do
    reset_timezone
  end

  test 'parses PID4NFDI training material cards' do
    ingestor = Ingestors::Pid4nfdiTrainingMaterialIngestor.new

    html = <<~HTML
      <html>
        <body>
          <div class="pid-card-grid">
            <div class="pid-card" data-type="Guide" data-provider="DOI" data-domain="general audience" data-lang="en">
              <h3>📘 <a href="https://doi.org/10.5281/zenodo.4574565">PIDs 101: A Beginners' Guide to Persistent Identifiers</a></h3>
              <p class="pid-description">Whether you are new to the world of persistent identifiers or just in need of a basic PID refresher, this introductory session is for you!</p>
              <div class="pid-types-badges">
                <span class="pid-type-badge">DOI</span>
                <span class="pid-type-badge">ORCID</span>
              </div>
              <div class="pid-details" hidden>
                <dl class="pid-metadata">
                  <dt>Authors:</dt>
                  <dd>Alice Meadows, Helena Cousijn, Maria Gould, Ginny Hendricks, Julie Petro, &amp; Natasha Simons</dd>
                  <dt>Contributors:</dt>
                  <dd>Meadows, Alice; Haak, Laurel L.; Brown, Josh</dd>
                  <dt>Proficiency Level:</dt>
                  <dd>novice, advanced beginner, proficient</dd>
                  <dt>Target Group:</dt>
                  <dd>data stewards, repository managers</dd>
                  <dt>License:</dt>
                  <dd>CC-BY-4.0</dd>
                  <dt>Learning Outcomes:</dt>
                  <dd>Explain what a persistent identifier is. Identify which objects in your repository can receive a PID.</dd>
                </dl>
              </div>
            </div>

            <div class="pid-card" data-type="video" data-provider="DataCite" data-domain="life sciences">
              <h3>🎥 <a href="https://example.org/pid-video">What are Persistent Identifiers and why to use them?</a></h3>
              <p class="pid-description">A short video explaining what persistent identifiers are and why they are important.</p>
            </div>

            <div class="pid-card" data-type="Guide">
              <h3>📘 <a href="https://example.org/broken">Broken material</a></h3>
            </div>
          </div>
        </body>
      </html>
    HTML

    page_url = 'https://pid.services.base4nfdi.de/resources/training-material/'
    record_url = 'https://zenodo.org/api/records/4574565'
    record = {
      doi: '10.5281/zenodo.4574566',
      conceptdoi: '10.5281/zenodo.4574565',
      metadata: {
        title: 'Title in the archive',
        description: 'Description in the archive',
        resource_type: { type: 'presentation' },
        license: { id: 'cc-by-sa-4.0' },
        keywords: ['doi', 'Identifier systems'],
        publication_date: '2021-01-27',
        creators: [{ name: 'Meadows, Alice', orcid: '0000-0003-2161-3781' }, { name: 'Unlisted Author' }]
      }
    }
    responses = { page_url => html, record_url => record.to_json }
    ingestor.stub(:open_url, ->(url, **) { StringIO.new(responses.fetch(url)) }) do
      ingestor.read(page_url)
    end

    assert_equal 2, ingestor.materials.length

    guide = ingestor.materials.find { |material| material.url == 'https://doi.org/10.5281/zenodo.4574565' }
    refute_nil guide
    assert_equal "PIDs 101: A Beginners' Guide to Persistent Identifiers", guide.title
    assert_includes guide.description, 'basic PID refresher'
    assert_equal '10.5281/zenodo.4574565', guide.doi
    assert_equal Date.new(2021, 1, 27), guide.date_published
    refute_includes guide.to_h, :version
    assert_equal 'CC-BY-4.0', guide.licence
    assert_equal ['guide'], guide.resource_type
    assert_equal 'advanced', guide.difficulty_level
    assert_equal ['data stewards', 'repository managers'], guide.target_audience
    assert_includes guide.learning_objectives, 'Identify which objects'
    assert_equal ['DOI', 'general audience', 'ORCID', 'Identifier systems'], guide.keywords
    assert_equal ['Alice Meadows', 'Helena Cousijn', 'Maria Gould', 'Ginny Hendricks', 'Julie Petro', 'Natasha Simons'],
                 guide.authors.map { |author| author[:name] }
    assert_equal '0000-0003-2161-3781', guide.authors.first[:orcid]
    assert_equal ['Meadows, Alice', 'Haak, Laurel L.', 'Brown, Josh'],
                 guide.contributors.map { |contributor| contributor[:name] }

    video = ingestor.materials.find { |material| material.url == 'https://example.org/pid-video' }
    refute_nil video
    assert_equal ['video'], video.resource_type

    assert_includes ingestor.messages, 'Skipping PID4NFDI training material due to missing required fields (title/url/description)'
  end

  test 'ingests materials from the live PID4NFDI training page' do
    ingestor = Ingestors::Pid4nfdiTrainingMaterialIngestor.new
    source = @content_provider.sources.build(
      url: 'https://pid.services.base4nfdi.de/resources/training-material/',
      method: 'pid4nfdi_training_material',
      enabled: true
    )

    with_net_connection do
      ingestor.read(source.url)
    end

    assert_operator ingestor.materials.length, :>, 0
    assert(ingestor.materials.all? { |material| material.title.present? && material.url.present? && material.description.present? })

    known_title = "PIDs 101: A Beginners' Guide to Persistent Identifiers"
    known_url = 'https://doi.org/10.5281/zenodo.4574566'
    known = ingestor.materials.find { |material| material.title == known_title && material.url == known_url }
    refute_nil known

    assert_equal known_title, known.title
    assert_equal known_url, known.url
    assert_includes known.description, 'Whether you are new to the world of persistent identifiers'
    assert_equal '10.5281/zenodo.4574566', known.doi
    assert_includes known.resource_type, 'guide'
    assert_includes known.authors.map { |author| author[:name] }, 'Alice Meadows'

    before_count = Material.count
    ingestor.write(@user, @content_provider)
    assert_equal 0, ingestor.stats[:materials][:rejected]
    assert_operator Material.count - before_count, :>, 0

    persisted = Material.find_by(title: known_title, url: known_url)
    refute_nil persisted
    assert_includes persisted.description, 'Whether you are new to the world of persistent identifiers'
    assert_equal '10.5281/zenodo.4574566', persisted.doi
  end
end
