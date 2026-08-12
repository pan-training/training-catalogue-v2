require 'test_helper'
require 'stringio'

class EudatTrainingIngestorTest < ActiveSupport::TestCase
  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
  end

  teardown do
    reset_timezone
  end

  test 'parses EUDAT presentations and github repositories from the site' do
    ingestor = Ingestors::EudatTrainingIngestor.new

    landing_html = <<~HTML
      <html>
        <body>
          <main>
            <article>
              <table>
                <tr>
                  <td>
                    <p><a href="/b2share-training-suite"><strong>B2SHARE</strong></a></p>
                  </td>
                </tr>
              </table>
            </article>
          </main>
        </body>
      </html>
    HTML

    module_html = <<~HTML
      <html>
        <body>
          <main>
            <table>
              <tr>
                <td>
                  <iframe src="https://www.slideshare.net/slideshow/eudat-b2share-eudats-repository-service/77329302"></iframe>
                </td>
                <td>
                  <p><strong>EUDAT B2SHARE - Presentation</strong></p>
                  <p>B2SHARE is a user-friendly, reliable and trustworthy way for researchers to store and share research data.</p>
                  <p><a href="https://www.slideshare.net/EUDAT/eudat-b2share-eudats-repository-service">Click here to download the presentation.</a></p>
                </td>
              </tr>
              <tr>
                <td>
                  <iframe src="https://www.slideshare.net/slideshow/broken"></iframe>
                </td>
                <td>
                  <p><strong>Broken row</strong></p>
                </td>
              </tr>
              <tr>
                <td>
                  <p>Training links and repo links can coexist on the same page.</p>
                </td>
              </tr>
            </table>
          </main>
        </body>
      </html>
    HTML

    repo_specs = [
      {
        owner: 'EUDAT-Training',
        repo: 'B2SAFE-B2STAGE-Training',
        label: 'B2SAFE/B2STAGE Training',
        url: 'https://github.com/EUDAT-Training/B2SAFE-B2STAGE-Training'
      },
      {
        owner: 'EUDAT-Training',
        repo: 'B2SHARE-Training',
        label: 'B2SHARE Training',
        url: 'https://github.com/EUDAT-Training/B2SHARE-Training'
      },
      {
        owner: 'EUDAT-Training',
        repo: 'B2FIND-Training',
        label: 'B2FIND Training',
        url: 'https://github.com/EUDAT-Training/B2FIND-Training'
      }
    ]

    pages = {
      'https://eudat.eu/eudat-training' => landing_html,
      'https://eudat.eu/b2share-training-suite' => module_html,
      'https://github.com/EUDAT-Training/B2SAFE-B2STAGE-Training' => <<~HTML,
        <html>
          <body>
            <main>
              <a href="/EUDAT-Training/B2SAFE-B2STAGE-Training/tree/master/ExampleTrainings">ExampleTrainings</a>
              <a href="/EUDAT-Training/B2SAFE-B2STAGE-Training/blob/master/06-B2SAFE-handson.md">06-B2SAFE-handson.md</a>
              <a href="/EUDAT-Training/B2SAFE-B2STAGE-Training/blob/master/README.md">README.md</a>
            </main>
          </body>
        </html>
      HTML
      'https://github.com/EUDAT-Training/B2SAFE-B2STAGE-Training/tree/master/ExampleTrainings' => <<~HTML,
        <html>
          <body>
            <main>
              <a href="/EUDAT-Training/B2SAFE-B2STAGE-Training/blob/master/ExampleTrainings/B2HANDLE-Demo.md">B2HANDLE-Demo.md</a>
            </main>
          </body>
        </html>
      HTML
      'https://raw.githubusercontent.com/EUDAT-Training/B2SAFE-B2STAGE-Training/master/06-B2SAFE-handson.md' => <<~MD,
        # EUDAT B2SAFE hands-on
        This hands-on will illustrate how B2SAFE rules can be employed to manage data across iRODS zones by policies.
      MD
      'https://raw.githubusercontent.com/EUDAT-Training/B2SAFE-B2STAGE-Training/master/ExampleTrainings/B2HANDLE-Demo.md' => <<~MD,
        # B2HANDLE demo
        This example shows how to work with persistent identifiers using B2HANDLE.
      MD
      'https://github.com/EUDAT-Training/B2SHARE-Training' => <<~HTML,
        <html>
          <body>
            <main>
              <a href="/EUDAT-Training/B2SHARE-Training/tree/master/deploy">deploy</a>
              <a href="/EUDAT-Training/B2SHARE-Training/blob/master/README.md">README.md</a>
            </main>
          </body>
        </html>
      HTML
      'https://github.com/EUDAT-Training/B2SHARE-Training/tree/master/deploy' => <<~HTML,
        <html>
          <body>
            <main>
              <a href="/EUDAT-Training/B2SHARE-Training/blob/master/deploy/00_Introduction.md">00_Introduction.md</a>
              <a href="/EUDAT-Training/B2SHARE-Training/blob/master/deploy/04_Installation.md">04_Installation.md</a>
            </main>
          </body>
        </html>
      HTML
      'https://raw.githubusercontent.com/EUDAT-Training/B2SHARE-Training/master/deploy/00_Introduction.md' => <<~MD,
        # Introduction
        Before B2SHARE is actually installed and deployed, it is important to learn how B2SHARE is structured.
      MD
      'https://github.com/EUDAT-Training/B2FIND-Training' => <<~HTML,
        <html>
          <body>
            <main>
              <a href="/EUDAT-Training/B2FIND-Training/blob/master/05-using-B2FIND.md">05-using-B2FIND.md</a>
              <a href="/EUDAT-Training/B2FIND-Training/tree/master/mapfiles">mapfiles</a>
            </main>
          </body>
        </html>
      HTML
      'https://github.com/EUDAT-Training/B2FIND-Training/tree/master/mapfiles' => <<~HTML,
        <html>
          <body>
            <main>
              <a href="/EUDAT-Training/B2FIND-Training/blob/master/03.a-map-metadata.md">03.a-map-metadata.md</a>
            </main>
          </body>
        </html>
      HTML
      'https://raw.githubusercontent.com/EUDAT-Training/B2FIND-Training/master/05-using-B2FIND.md' => <<~MD
        # Using B2FIND
        This document describes how to browse and search in the metadata catalogue and access referenced data using the B2FIND service using the CKAN API.
      MD
    }

    ingestor.define_singleton_method(:open_url) do |url, **_kwargs|
      StringIO.new(pages.fetch(url))
    end

    ingestor.stub(:github_repo_specs, repo_specs) do
      ingestor.read('https://eudat.eu/eudat-training')
    end

    assert_equal 5, ingestor.materials.length

    presentation = ingestor.materials.find { |material| material.title == 'EUDAT B2SHARE - Presentation' }
    refute_nil presentation
    assert_equal 'https://www.slideshare.net/EUDAT/eudat-b2share-eudats-repository-service', presentation.url
    assert_includes presentation.description, 'store and share research data'
    assert_equal ['presentation'], presentation.resource_type
    assert_equal 'notspecified', presentation.difficulty_level
    assert_includes presentation.keywords, 'B2SHARE'

    github_material = ingestor.materials.find { |material| material.url == 'https://github.com/EUDAT-Training/B2SAFE-B2STAGE-Training/blob/master/06-B2SAFE-handson.md' }
    refute_nil github_material
    assert_equal 'B2SAFE/B2STAGE Training - EUDAT B2SAFE hands-on', github_material.title
    assert_includes github_material.description, 'B2SAFE rules can be employed'
    assert_equal ['tutorial'], github_material.resource_type
    assert_equal 'intermediate', github_material.difficulty_level
    assert_includes github_material.keywords, 'B2SAFE'
    assert_includes github_material.keywords, 'iRODS'

    assert_includes ingestor.materials.map(&:url), 'https://github.com/EUDAT-Training/B2SHARE-Training/blob/master/deploy/00_Introduction.md'
    assert_includes ingestor.materials.map(&:url), 'https://github.com/EUDAT-Training/B2FIND-Training/blob/master/05-using-B2FIND.md'

    assert_includes ingestor.messages, 'Skipping EUDAT training presentation due to missing required fields (title/url/description)'
  end

  test 'ingests presentations and github repositories from the live site' do
    ingestor = Ingestors::EudatTrainingIngestor.new
    source = @content_provider.sources.build(
      url: 'https://eudat.eu/eudat-training',
      method: 'eudat_training',
      enabled: true
    )

    with_net_connection do
      ingestor.read(source.url)
    end

    assert_operator ingestor.materials.length, :>, 0

    presentation = ingestor.materials.find do |material|
      material.title == 'EUDAT B2SHARE - Presentation' && material.url.include?('slideshare.net')
    end
    refute_nil presentation
    assert_includes presentation.description, 'store and share small-scale research data'

    github_material = ingestor.materials.find do |material|
      material.url == 'https://github.com/EUDAT-Training/B2SAFE-B2STAGE-Training/blob/master/06-B2SAFE-handson.md'
    end
    refute_nil github_material
    assert_equal 'B2SAFE/B2STAGE Training - EUDAT B2SAFE hands-on', github_material.title
    assert_includes github_material.description, 'B2SAFE rules can be employed'
    assert_equal ['tutorial'], github_material.resource_type
    assert_equal 'intermediate', github_material.difficulty_level
    assert_includes github_material.keywords, 'B2SAFE'

    before_count = Material.count
    ingestor.write(@user, @content_provider)

    assert_operator Material.count - before_count, :>, 0
    persisted_presentation = Material.find_by(title: 'EUDAT B2SHARE - Presentation')
    refute_nil persisted_presentation
    assert_includes persisted_presentation.description, 'store and share small-scale research data'
  end
end
