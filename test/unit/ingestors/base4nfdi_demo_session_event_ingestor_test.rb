require 'test_helper'
require 'stringio'

class Base4nfdiDemoSessionEventIngestorTest < ActiveSupport::TestCase
  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
  end

  teardown do
    reset_timezone
  end

  test 'parses Base4NFDI demo session images' do
    ingestor = Ingestors::Base4nfdiDemoSessionEventIngestor.new

    html = <<~HTML
      <html>
        <body>
          <div class="u-layout-row">
            <div class="u-layout-cell">
              <div class="u-container-layout">
                <img alt="Advertising image for Base4NFDI Demo Session with DMP4NFDI on February 10, 2026, 1:30-2:30 pm" src="dmp.png">
              </div>
            </div>
            <div class="u-layout-cell">
              <p>VIDEO NOW ONLINE</p>
              <iframe src="https://www.youtube-nocookie.com/embed/hCpJe5wvEwo?mute=0&amp;controls=0"></iframe>
            </div>
          </div>

          <div class="u-layout-row">
            <div class="u-layout-cell">
              <div class="u-container-layout">
                <img alt="Advertising image for Base4NFDI Demo Session with Accounting4NFDI on July 28, 2026, 1:30-2:30 pm" src="accounting.png">
              </div>
            </div>
            <div class="u-layout-cell">
              <p>Slides as <a href="https://base4nfdi.de/slides.pdf">.pdf</a></p>
            </div>
          </div>

          <div class="u-layout-row">
            <div class="u-layout-cell">
              <div class="u-container-layout">
                <img alt="Advertising image for Base4NFDI Demo Session with Broken" src="broken.png">
              </div>
            </div>
          </div>
        </body>
      </html>
    HTML

    ingestor.stub(:open_url, StringIO.new(html)) do
      ingestor.read('https://base4nfdi.de/news-events/events/demo-sessions-2026')
    end

    assert_equal 2, ingestor.events.length

    dmp = ingestor.events.find { |event| event.title == 'Base4NFDI Demo Session: DMP4NFDI' }
    refute_nil dmp
    assert_equal 'https://www.youtube.com/watch?v=hCpJe5wvEwo', dmp.url
    assert_equal '2026-02-10 13:30', dmp.start.strftime('%Y-%m-%d %H:%M')
    assert_equal '2026-02-10 14:30', dmp.end.strftime('%Y-%m-%d %H:%M')
    assert_equal 'Europe/Berlin', dmp.timezone
    assert dmp.online
    assert_equal ['meetings_and_conferences'], dmp.event_types
    assert_includes dmp.description, 'DMP4NFDI'
    assert_includes dmp.description, 'VIDEO NOW ONLINE'
    assert_includes dmp.keywords, 'Base4NFDI'
    assert_equal 'Base4NFDI', dmp.organizer

    accounting = ingestor.events.find { |event| event.title == 'Base4NFDI Demo Session: Accounting4NFDI' }
    refute_nil accounting
    assert_equal 'https://base4nfdi.de/news-events/events/demo-sessions-2026#demo-session-accounting4nfdi-2026-07-28',
                 accounting.url
    assert_equal '2026-07-28 13:30', accounting.start.strftime('%Y-%m-%d %H:%M')
    assert_includes accounting.description, 'Slides as .pdf'

    assert_includes ingestor.messages,
                    'Skipping Base4NFDI demo session due to unrecognised image alt text: ' \
                    'Advertising image for Base4NFDI Demo Session with Broken'
  end

  test 'ingests events from the live Base4NFDI demo sessions page' do
    ingestor = Ingestors::Base4nfdiDemoSessionEventIngestor.new
    source = @content_provider.sources.build(
      url: 'https://base4nfdi.de/news-events/events/demo-sessions-2026',
      method: 'base4nfdi_demo_session',
      enabled: true
    )

    with_net_connection do
      ingestor.read(source.url)
    end

    assert_operator ingestor.events.length, :>, 0
    assert(ingestor.events.all? { |event| event.title.present? && event.url.present? && event.start.present? && event.end.present? })

    known_title = 'Base4NFDI Demo Session: DMP4NFDI'
    known_url = 'https://www.youtube.com/watch?v=hCpJe5wvEwo'
    known = ingestor.events.find { |event| event.title == known_title && event.url == known_url }
    refute_nil known

    assert_equal known_title, known.title
    assert_equal known_url, known.url
    assert_equal '2026-02-10 13:30', known.start.strftime('%Y-%m-%d %H:%M')
    assert_equal '2026-02-10 14:30', known.end.strftime('%Y-%m-%d %H:%M')
    assert_equal 'Europe/Berlin', known.timezone
    assert_includes known.description, 'Live demo session'

    previously_imported = Event.create!(
      title: known_title,
      url: "#{source.url}#demo-session-dmp4nfdi-2026-02-10",
      start: known.start,
      end: known.end,
      timezone: known.timezone,
      online: true,
      user: @user,
      content_provider: @content_provider
    )
    before_count = Event.count
    ingestor.write(@user, @content_provider)
    assert_equal 0, ingestor.stats[:events][:rejected]
    assert_operator Event.count - before_count, :>, 0

    persisted = Event.find_by(title: known_title, url: known_url)
    refute_nil persisted
    assert_equal previously_imported.id, persisted.id
    assert_equal '2026-02-10 13:30', persisted.start.in_time_zone('Europe/Berlin').strftime('%Y-%m-%d %H:%M')
    assert_equal 'Europe/Berlin', ActiveSupport::TimeZone[persisted.timezone].tzinfo.identifier
  end
end
