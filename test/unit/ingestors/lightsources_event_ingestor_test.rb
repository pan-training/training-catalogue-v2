require 'test_helper'
require 'stringio'

class LightsourcesEventIngestorTest < ActiveSupport::TestCase
  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
    mock_nominatim
  end

  teardown do
    reset_timezone
  end

  test 'parses events from lightsources vsel markup' do
    ingestor = Ingestors::LightsourcesEventIngestor.new

    html = <<~HTML
      <html>
        <body>
          <div id="vsel">
            <div id="event-1" class="vsel-content conference location_europe vsel-upcoming">
              <div class="vsel-meta">
                <h3 class="vsel-meta-title">Conference Event</h3>
                <div class="vsel-meta-date vsel-meta-start-date"><span>2026/04/13</span></div>
                <div class="vsel-meta-date vsel-meta-end-date">till <span>2026/04/17</span></div>
                <div class="vsel-meta-location">Location: <span>Oxford, UK</span></div>
                <div class="vsel-meta-link"><a href="https://example.org/conf">Info</a></div>
              </div>
              <div class="vsel-info"><div class="vsel-text"><p>Conference description</p></div></div>
            </div>

            <div id="event-2" class="vsel-content training training-school location_americas vsel-upcoming">
              <div class="vsel-meta">
                <h3 class="vsel-meta-title">Training Event</h3>
                <div class="vsel-meta-date vsel-meta-single-date">Date: <span>2026/06/02</span></div>
                <div class="vsel-meta-location">Location: <span>Online</span></div>
                <div class="vsel-meta-link"><a href="https://example.org/train">Info</a></div>
              </div>
              <div class="vsel-info"><div class="vsel-text"><p>Training description</p></div></div>
            </div>

            <div id="event-3" class="vsel-content proposal-deadlines location_europe vsel-upcoming">
              <div class="vsel-meta">
                <h3 class="vsel-meta-title">Proposal Deadline</h3>
                <div class="vsel-meta-date vsel-meta-start-date"><span>2026/07/01</span></div>
                <div class="vsel-meta-date vsel-meta-end-date">till <span>2026/12/31</span></div>
                <div class="vsel-meta-location">Location: <span>Berlin, Germany</span></div>
                <div class="vsel-meta-link"><a href="https://example.org/proposal">Info</a></div>
              </div>
              <div class="vsel-info"><div class="vsel-text"><code><p class="wp-block-paragraph">The next submission for proposals for AP40 is open.</p><p class="wp-block-paragraph">For submissions of proposals please see here: <a href="https://example.org/beamtime">Apply for beamtime</a>.</p></code></div></div>
            </div>

            <div id="event-4" class="vsel-content conference location_europe vsel-upcoming">
              <div class="vsel-meta">
                <h3 class="vsel-meta-title">Missing Link Event</h3>
                <div class="vsel-meta-date vsel-meta-start-date"><span>2026/10/05</span></div>
              </div>
            </div>

            <div id="event-5" class="vsel-content conference location_europe vsel-upcoming">
              <div class="vsel-meta">
                <h3 class="vsel-meta-title">Broken Date Event</h3>
                <div class="vsel-meta-date vsel-meta-error">Error: please reset date.</div>
                <div class="vsel-meta-link"><a href="https://example.org/broken">Info</a></div>
              </div>
            </div>
          </div>
        </body>
      </html>
    HTML

    ingestor.stub(:open_url, StringIO.new(html)) do
      ingestor.read('https://lightsources.org/for-users/events/')
    end

    assert_equal 3, ingestor.events.length

    conference = ingestor.events.find { |e| e.title == 'Conference Event' }
    refute_nil conference
    assert_equal 'https://example.org/conf', conference.url
    assert_equal ['meetings_and_conferences'], conference.event_types
    assert_equal Time.zone.parse('2026/04/13'), conference.start
    assert_equal Time.zone.parse('2026/04/17'), conference.end
    refute conference.online

    training = ingestor.events.find { |e| e.title == 'Training Event' }
    refute_nil training
    assert_equal ['workshops_and_courses'], training.event_types
    assert_equal Time.zone.parse('2026/06/02'), training.start
    assert_equal Time.zone.parse('2026/06/02'), training.end
    assert training.online

    proposal = ingestor.events.find { |e| e.title == 'Proposal Deadline' }
    refute_nil proposal
    assert_equal [], proposal.event_types
    assert_equal Time.zone.parse('2026/07/01'), proposal.start
    assert_equal Time.zone.parse('2026/12/31'), proposal.end
    assert_includes proposal.description, '[Apply for beamtime](https://example.org/beamtime)'
    refute_includes proposal.description, '<a href='
    refute_includes proposal.description, '<code>'
    refute_includes proposal.description, '`'
  end

  test 'ingests events from lightsources live page' do
    ingestor = Ingestors::LightsourcesEventIngestor.new
    source = @content_provider.sources.build(
      url: 'https://lightsources.org/for-users/events/',
      method: 'lightsources_event',
      enabled: true
    )

    with_net_connection do
      ingestor.read(source.url)
    end

    assert_operator ingestor.events.length, :>, 0
    assert(ingestor.events.all? { |event| event.title.present? && event.url.present? && event.start.present? })

    known_title = 'HAXPES 2026 – 11th International Conference on Hard X-ray Photoelectron Spectroscopy'
    known_url = 'https://www.diamond.ac.uk/Conference/HAXPES2026.html'
    known_event = ingestor.events.find { |event| event.title == known_title && event.url == known_url }
    refute_nil known_event

    assert_equal known_title, known_event.title
    assert_equal known_url, known_event.url
    assert_equal Time.zone.parse('2026/04/13'), known_event.start
    assert_equal Time.zone.parse('2026/04/17'), known_event.end
    assert_equal 'Worcester College, Oxford, UK', known_event.venue
    assert_equal false, known_event.online
    assert_equal ['meetings_and_conferences'], known_event.event_types
    assert_equal 'Lightsources.org', known_event.source
    refute_nil known_event.description
    refute_empty known_event.description
    assert_includes known_event.description, 'HAXPES 2026'
    assert_includes known_event.description, 'Hard X-ray Photoelectron Spectroscopy'

    before_count = Event.count
    ingestor.write(@user, @content_provider)
    added_count = Event.count - before_count

    assert_operator added_count, :>, 0
    assert_operator added_count, :<=, ingestor.events.length
    assert_operator ingestor.stats[:events][:added], :>, 0

    persisted_known = Event.find_by(title: known_title, url: known_url)
    refute_nil persisted_known
    assert_equal known_event.title, persisted_known.title
    assert_equal known_event.url, persisted_known.url
    assert_equal known_event.start.to_date, persisted_known.start.to_date
    assert_equal known_event.end.to_date, persisted_known.end.to_date
    assert_equal 9, persisted_known.start.hour
    assert_equal 17, persisted_known.end.hour
    assert_equal known_event.venue, persisted_known.venue
    assert_equal known_event.online, persisted_known.online?
    assert_equal known_event.event_types, persisted_known.event_types
    assert_equal known_event.source, persisted_known.source
    refute_nil persisted_known.description
    refute_empty persisted_known.description
    assert_includes persisted_known.description, 'HAXPES 2026'
    assert_includes persisted_known.description, 'Hard X-ray Photoelectron Spectroscopy'

    sample = Event.find_by(url: ingestor.events.first.url)
    refute_nil sample
    assert_equal 'Lightsources.org', sample.source
  end
end
