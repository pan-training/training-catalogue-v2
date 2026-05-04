require 'test_helper'
require 'stringio'

class HmcRecommendedMaterialIngestorTest < ActiveSupport::TestCase
  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
  end

  teardown do
    reset_timezone
  end

  test 'parses HMC recommended material cards' do
    ingestor = Ingestors::HmcRecommendedMaterialIngestor.new

    html = <<~HTML
      <html>
        <body>
          <main>
            <div class="bg-white shadow-elevated flex flex-col relative">
              <div class="relative">
                <a href="https://www.howtofair.dk/about/" target="_blank" aria-label="HOW TO FAIR">
                  <div class="image-container"><img src="example.png" alt=""></div>
                </a>
              </div>
              <div class="flex flex-grow flex-col p-4">
                <h3>HOW TO FAIR</h3>
                <div>
                  Overview of the FAIR principles and option to deepen the knowledge with "self-training modules"
                </div>
                <a href="https://www.howtofair.dk/about/" aria-label="read more">read more</a>
              </div>
            </div>

            <div class="bg-white shadow-elevated flex flex-col relative">
              <div class="relative">
                <a href="https://www.fosteropenscience.eu/toolkit" target="_blank" aria-label="FOSTER"></a>
              </div>
              <div class="flex flex-grow flex-col p-4">
                <h3>FOSTER</h3>
                <div>
                  The FOSTER e-learning platform offers open educational resources about Open Science strategies and skills.
                </div>
                <a href="https://www.fosteropenscience.eu/toolkit" aria-label="read more">read more</a>
              </div>
            </div>

            <div class="bg-white shadow-elevated flex flex-col relative">
              <div class="flex flex-grow flex-col p-4">
                <h3>Broken material</h3>
                <a href="https://example.org/broken" aria-label="read more">read more</a>
              </div>
            </div>
          </main>
        </body>
      </html>
    HTML

    ingestor.stub(:open_url, StringIO.new(html)) do
      ingestor.read('https://helmholtz-metadaten.de/self-learning-recommendations')
    end

    assert_equal 2, ingestor.materials.length

    how_to_fair = ingestor.materials.find { |material| material.title == 'HOW TO FAIR' }
    refute_nil how_to_fair
    assert_equal 'https://www.howtofair.dk/about/', how_to_fair.url
    assert_includes how_to_fair.description, 'self-training modules'

    foster = ingestor.materials.find { |material| material.title == 'FOSTER' }
    refute_nil foster
    assert_equal 'https://www.fosteropenscience.eu/toolkit', foster.url
    assert_includes foster.description, 'open educational resources'

    assert_includes ingestor.messages, 'Skipping HMC recommended material due to missing required fields (title/url/description)'
  end

  test 'ingests materials from HMC recommended materials live page' do
    ingestor = Ingestors::HmcRecommendedMaterialIngestor.new
    source = @content_provider.sources.build(
      url: 'https://helmholtz-metadaten.de/self-learning-recommendations',
      method: 'hmc_recommended_material',
      enabled: true
    )

    with_net_connection do
      ingestor.read(source.url)
    end

    assert_operator ingestor.materials.length, :>, 0
    assert(ingestor.materials.all? { |material| material.title.present? && material.url.present? && material.description.present? })

    known_title = 'HOW TO FAIR'
    known_url = 'https://www.howtofair.dk/about/'
    known_material = ingestor.materials.find { |material| material.title == known_title && material.url == known_url }
    refute_nil known_material

    assert_equal known_title, known_material.title
    assert_equal known_url, known_material.url
    refute_nil known_material.description
    refute_empty known_material.description
    assert_includes known_material.description, 'self-training modules'

    before_count = Material.count
    ingestor.write(@user, @content_provider)
    added_count = Material.count - before_count

    assert_operator added_count, :>, 0
    assert_operator added_count, :<=, ingestor.materials.length
    assert_operator ingestor.stats[:materials][:added], :>, 0

    persisted_known = Material.find_by(title: known_title, url: known_url)
    refute_nil persisted_known
    assert_equal known_material.title, persisted_known.title
    assert_equal known_material.url, persisted_known.url
    assert_equal 'Another Portal Provider', persisted_known.content_provider.title
    refute_nil persisted_known.description
    refute_empty persisted_known.description
    assert_includes persisted_known.description, 'self-training modules'

    sample = Material.find_by(url: ingestor.materials.first.url)
    refute_nil sample
    assert_equal 'Another Portal Provider', sample.content_provider.title
  end
end
