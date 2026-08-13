require 'test_helper'
require 'stringio'

class DaphneEventIngestorTest < ActiveSupport::TestCase
  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
  end

  teardown do
    reset_timezone
  end

  test 'parses DAPHNE upcoming events from table markup' do
    ingestor = Ingestors::DaphneEventIngestor.new

    html = <<~HTML
      <html>
        <body>
          <table>
            <tbody>
              <tr>
                <td><strong>18th to 19th of June, 2026</strong></td>
                <td>
                  <p><strong>2nd ErUM Transfer Workshop - ErUM Scientists &amp; Industry in Dialogue</strong>, DESY Hamburg</p>
                  <p><a href="https://indico.desy.de/event/49825/">More information &amp; registration</a></p>
                </td>
              </tr>
              <tr>
                <td><strong>August 24–28, 2026</strong></td>
                <td>
                  <p><strong>Data Management and Scientific Computing (DMSC) Summer School</strong>, LYNGBY, DENMARK</p>
                  <p><a href="https://indico.ess.eu/event/3961/">Indico page</a></p>
                </td>
              </tr>
              <tr>
                <td><strong>Broken date</strong></td>
                <td>
                  <p><strong>Broken event</strong></p>
                  <p><a href="https://example.org/broken">More info</a></p>
                </td>
              </tr>
            </tbody>
          </table>
        </body>
      </html>
    HTML

    ingestor.stub(:open_url, StringIO.new(html)) do
      ingestor.read('https://www.daphne4nfdi.de/english/86.php')
    end

    assert_equal 2, ingestor.events.length

    workshop = ingestor.events.find { |event| event.title == '2nd ErUM Transfer Workshop - ErUM Scientists & Industry in Dialogue' }
    refute_nil workshop
    assert_equal 'https://indico.desy.de/event/49825/', workshop.url
    assert_equal Time.zone.local(2026, 6, 18), workshop.start
    assert_equal Time.zone.local(2026, 6, 19), workshop.end
    assert_equal 'DAPHNE4NFDI', workshop.source
    assert_includes workshop.description, 'DESY Hamburg'

    school = ingestor.events.find { |event| event.title == 'Data Management and Scientific Computing (DMSC) Summer School' }
    refute_nil school
    assert_equal Time.zone.local(2026, 8, 24), school.start
    assert_equal Time.zone.local(2026, 8, 28), school.end
    assert_equal 'https://indico.ess.eu/event/3961/', school.url

    assert_includes ingestor.messages, 'Skipping DAPHNE event due to missing required fields (title/url/start date)'
  end

  test 'ingests events from the live DAPHNE upcoming events page' do
    ingestor = Ingestors::DaphneEventIngestor.new
    source = @content_provider.sources.build(
      url: 'https://www.daphne4nfdi.de/english/86.php',
      method: 'daphne_event',
      enabled: true
    )

    with_net_connection do
      ingestor.read(source.url)
    end

    assert_operator ingestor.events.length, :>, 0
    assert(ingestor.events.all? { |event| event.title.present? && event.url.present? && event.start.present? })

    known_title = '2nd ErUM Transfer Workshop - ErUM Scientists & Industry in Dialogue'
    known_url = 'https://indico.desy.de/event/49825/'
    known_event = ingestor.events.find { |event| event.title == known_title && event.url == known_url }
    refute_nil known_event

    assert_equal known_title, known_event.title
    assert_equal known_url, known_event.url
    assert_equal Time.zone.parse('2026-06-18'), known_event.start
    assert_equal Time.zone.parse('2026-06-19'), known_event.end
    assert_equal 'DAPHNE4NFDI', known_event.source
    refute_nil known_event.description
    refute_empty known_event.description
    assert_includes known_event.description, 'DESY Hamburg'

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
    assert_equal known_event.source, persisted_known.source
    refute_nil persisted_known.description
    refute_empty persisted_known.description
    assert_includes persisted_known.description, 'DESY Hamburg'

    sample = Event.find_by(url: ingestor.events.first.url)
    refute_nil sample
    assert_equal 'DAPHNE4NFDI', sample.source
  end
end
