require 'test_helper'
require 'stringio'

class DaphneLectureSeriesEventIngestorTest < ActiveSupport::TestCase
  PAGE_URL = 'https://events.hifis.net/event/4397/'.freeze
  SERIES_TITLE = 'Lecture series "Experiments and Data at Photon and Neutron Facilities"'.freeze
  SERIES_REFERENCE = 'the lecture series "Experiments and Data at Photon and Neutron Facilities"'.freeze
  BERLIN = ActiveSupport::TimeZone['Europe/Berlin'].freeze

  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
  end

  teardown do
    reset_timezone
  end

  test 'parses lecture rows from the DAPHNE lecture series table' do
    ingestor = Ingestors::DaphneLectureSeriesEventIngestor.new

    html = <<~HTML
      <html>
        <head>
          <meta property="og:title" content="#{CGI.escapeHTML(SERIES_TITLE)}">
        </head>
        <body>
          <div class="infoline date">
            <time datetime="2026-10-27T14:30:00+00:00">27 Oct 2026, 15:30</time>
            <time datetime="2027-03-02T16:00:00+00:00">2 Mar 2027, 17:00</time>
            <span class="timezone" aria-hidden="true">Europe/Berlin</span>
          </div>
          <div class="infoline location">
            <div class="place">Zoom</div>
          </div>
          <div itemprop="description">
            <p>This lecture series, organized by the DAPHNE4NFDI consortium, aims at introducing several experimental techniques.</p>
            <p>The zoom-link is only provided to registered participants.</p>
            <table>
              <tbody>
                <tr><td><strong>#</strong></td><td><strong>date</strong></td><td><strong>Title</strong></td></tr>
                <tr>
                  <td>1</td>
                  <td>27.10.2026</td>
                  <td>General introduction about Photon and Neutron data and FAIRification of these</td>
                </tr>
                <tr>
                  <td>2</td>
                  <td>03.11.2026</td>
                  <td>X-ray and neutron scattering: Analogies and differences</td>
                </tr>
                <tr>
                  <td>3</td>
                  <td>not a date</td>
                  <td>Broken lecture</td>
                </tr>
              </tbody>
            </table>
          </div>
        </body>
      </html>
    HTML

    ingestor.stub(:open_url, StringIO.new(html)) do
      ingestor.read(PAGE_URL)
    end

    assert_equal 2, ingestor.events.length

    introduction = ingestor.events.find { |event| event.title.start_with?('General introduction') }
    refute_nil introduction
    assert_equal "#{PAGE_URL}#lecture-1", introduction.url
    assert_equal BERLIN.local(2026, 10, 27, 15, 30), introduction.start
    assert_equal BERLIN.local(2026, 10, 27, 17, 0), introduction.end
    assert_equal 'Europe/Berlin', introduction.timezone
    assert_equal 'Zoom', introduction.venue
    assert introduction.online
    assert_equal ['workshops_and_courses'], introduction.event_types
    assert_equal 'DAPHNE4NFDI', introduction.source
    assert_includes introduction.description, "Lecture 1 of #{SERIES_REFERENCE}."
    assert_includes introduction.description, 'DAPHNE4NFDI consortium'
    assert_includes introduction.description, 'zoom-link is only provided to registered participants'
    assert_includes introduction.description, "Further information and registration: #{PAGE_URL}"

    scattering = ingestor.events.find { |event| event.title == 'X-ray and neutron scattering: Analogies and differences' }
    refute_nil scattering
    assert_equal "#{PAGE_URL}#lecture-2", scattering.url
    assert_equal BERLIN.local(2026, 11, 3, 15, 30), scattering.start

    assert_includes ingestor.messages, 'Skipping DAPHNE lecture due to missing required fields (title/date)'
  end

  test 'ingests lectures from the live DAPHNE lecture series page' do
    ingestor = Ingestors::DaphneLectureSeriesEventIngestor.new
    source = @content_provider.sources.build(
      url: PAGE_URL,
      method: 'daphne_lecture_series_event',
      enabled: true
    )

    with_net_connection do
      ingestor.read(source.url)
    end

    assert_operator ingestor.events.length, :>, 0
    assert(ingestor.events.all? { |event| event.title.present? && event.url.present? && event.start.present? })

    known_title = 'General introduction about Photon and Neutron data and FAIRification of these (incl. course logistics)'
    known_url = "#{PAGE_URL}#lecture-1"
    known_event = ingestor.events.find { |event| event.title == known_title && event.url == known_url }
    refute_nil known_event

    assert_equal known_title, known_event.title
    assert_equal known_url, known_event.url
    assert_equal BERLIN.local(2026, 10, 27, 15, 30), known_event.start
    assert_equal BERLIN.local(2026, 10, 27, 17, 0), known_event.end
    assert_equal 'Europe/Berlin', known_event.timezone
    assert_equal 'Zoom', known_event.venue
    assert_equal 'DAPHNE4NFDI', known_event.source
    refute_nil known_event.description
    refute_empty known_event.description
    assert_includes known_event.description, "Lecture 1 of #{SERIES_REFERENCE}."
    assert_includes known_event.description, 'DAPHNE4NFDI'
    assert_includes known_event.description, 'zoom-link is only provided to registered participants'

    before_count = Event.count
    ingestor.write(@user, @content_provider)
    added_count = Event.count - before_count

    assert_equal ingestor.events.length, added_count
    assert_equal ingestor.events.length, ingestor.stats[:events][:added]

    persisted_known = Event.find_by(title: known_title, url: known_url)
    refute_nil persisted_known
    assert_equal known_event.title, persisted_known.title
    assert_equal known_event.url, persisted_known.url
    assert_equal known_event.start.to_i, persisted_known.start.to_i
    assert_equal known_event.end.to_i, persisted_known.end.to_i
    assert_equal 'Berlin', persisted_known.timezone
    assert_equal 'DAPHNE4NFDI', persisted_known.source
    refute_nil persisted_known.description
    assert_includes persisted_known.description, 'DAPHNE4NFDI'
  end
end
