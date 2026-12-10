require 'test_helper'
require 'stringio'

class Jupyter4nfdiTrainingMaterialIngestorTest < ActiveSupport::TestCase
  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
  end

  teardown do
    reset_timezone
  end

  test 'parses Jupyter4NFDI training module cards' do
    ingestor = Ingestors::Jupyter4nfdiTrainingMaterialIngestor.new

    html = <<~HTML
      <html>
        <body>
          <div class="j4n-card-grid">
            <a target="_blank" rel="noreferrer" href="https://nfdi-jupyter.github.io/learn-jupyter4nfdi-ready/" class="link j4n-card">
              <span class="j4n-tag">Reproducibility</span>
              <h3 class="relative group">
                <span class="heading-text">Prepare your project for Jupyter4NFDI</span>
                <a href="#prepare-your-project">¶</a>
              </h3>
              <p>Configure a repository and create a reproducible environment with repo2docker.</p>
              <span class="j4n-card-link">Open module →</span>
            </a>

            <a target="_blank" rel="noreferrer" href="https://nfdi-jupyter.github.io/learn-jupyter4nfdi-gpu/" class="link j4n-card">
              <span class="j4n-tag">Computing resources</span>
              <h3 class="relative group">
                <span class="heading-text">Getting access to GPUs</span>
                <a href="#getting-access-to-gpus">¶</a>
              </h3>
              <p>Request GPU access, understand GPU workloads, and explore possible acceleration.</p>
              <span class="j4n-card-link">Open module →</span>
            </a>

            <a target="_blank" rel="noreferrer" href="https://nfdi-jupyter.github.io/learn-jupyter4nfdi-broken/" class="link j4n-card">
              <span class="j4n-tag">Broken</span>
              <h3 class="relative group">
                <span class="heading-text">Broken module</span>
              </h3>
            </a>

            <a href="/training/learning-paths" class="link j4n-card j4n-card-feature">
              <span class="j4n-tag">Not sure where to start?</span>
              <h3 class="relative group"><span class="heading-text">Find your learning path</span></h3>
              <p>Follow a suggested sequence based on what you want to accomplish in your research.</p>
            </a>
          </div>
        </body>
      </html>
    HTML

    ingestor.stub(:open_url, StringIO.new(html)) do
      ingestor.read('https://nfdi-jupyter.github.io/training/')
    end

    assert_equal 2, ingestor.materials.length

    ready = ingestor.materials.find { |material| material.url == 'https://nfdi-jupyter.github.io/learn-jupyter4nfdi-ready/' }
    refute_nil ready
    assert_equal 'Prepare your project for Jupyter4NFDI', ready.title
    assert_includes ready.description, 'repo2docker'
    assert_equal ['module'], ready.resource_type
    assert_includes ready.keywords, 'Reproducibility'
    assert_includes ready.keywords, 'Jupyter4NFDI'
    assert_equal 'CC-BY-4.0', ready.licence
    assert_equal [{ name: 'Aleksandra Pawlik', orcid: '0000-0001-8418-6735' }], ready.authors

    assert_includes ingestor.messages, 'Skipping Jupyter4NFDI training module due to missing required fields (title/url/description)'
  end

  test 'ingests materials from the live Jupyter4NFDI training page' do
    ingestor = Ingestors::Jupyter4nfdiTrainingMaterialIngestor.new
    source = @content_provider.sources.build(
      url: 'https://nfdi-jupyter.github.io/training/',
      method: 'jupyter4nfdi_training_material',
      enabled: true
    )

    with_net_connection do
      ingestor.read(source.url)
    end

    assert_operator ingestor.materials.length, :>=, 5
    assert(ingestor.materials.all? { |material| material.title.present? && material.url.present? && material.description.present? })

    known_title = 'Prepare your project for Jupyter4NFDI'
    known_url = 'https://nfdi-jupyter.github.io/learn-jupyter4nfdi-ready/'
    known = ingestor.materials.find { |material| material.title == known_title && material.url == known_url }
    refute_nil known

    assert_equal known_title, known.title
    assert_equal known_url, known.url
    assert_includes known.description, 'repo2docker'
    assert_includes known.resource_type, 'module'
    assert_includes known.keywords, 'Reproducibility'
    assert_includes known.authors.map { |author| author[:name] }, 'Aleksandra Pawlik'

    before_count = Material.count
    ingestor.write(@user, @content_provider)
    assert_equal 0, ingestor.stats[:materials][:rejected]
    assert_operator Material.count - before_count, :>, 0

    persisted = Material.find_by(title: known_title, url: known_url)
    refute_nil persisted
    assert_includes persisted.description, 'repo2docker'
    assert_equal 'CC-BY-4.0', persisted.licence
  end
end
