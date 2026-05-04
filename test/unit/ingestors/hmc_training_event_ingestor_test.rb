require 'test_helper'
require 'stringio'

class HmcTrainingEventIngestorTest < ActiveSupport::TestCase
  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
  end

  teardown do
    reset_timezone
  end

  test 'parses Helmholtz HMC training cards' do
    ingestor = Ingestors::HmcTrainingEventIngestor.new

    html = <<~HTML
      <html>
        <body>
          <main>
            <div class="grid gap-4">
              <div class="training-card">
                <div class="flex flex-grow flex-col p-4">
                  <div>
                    <span class="text-xs tracking-widest text-gray-500">17.04.2026</span>
                    <span class="text-xs tracking-widest text-gray-500">| 09:00 - 12:30 CEST</span>
                  </div>
                  <h3 class="mb-4 text-lg">Metadata Management in Practice</h3>
                  <div class="mb-6 text-base text-gray-800">
                    <p>This online workshop introduces key essentials of metadata management.</p>
                  </div>
                  <a href="/events/metadata-management-practice-training-Apr26" class="mt-auto hmc-link" aria-label="read more">Read more</a>
                </div>
              </div>

              <div class="training-card">
                <div class="flex flex-grow flex-col p-4">
                  <div>
                    <span class="text-xs tracking-widest text-gray-500">29.09.2025</span>
                    <span class="mx-1">-</span>
                    <span class="text-xs tracking-widest text-gray-500">01.10.2025</span>
                  </div>
                  <h3 class="mb-4 text-lg">TEACH 5</h3>
                  <div class="mb-6 text-base text-gray-800">
                    <p>The annual conference for training and networking across Helmholtz.</p>
                  </div>
                  <a href="https://helmholtz-metadaten.de/events/teach-5" class="mt-auto hmc-link" aria-label="read more">Read more</a>
                </div>
              </div>

              <div class="training-card">
                <div class="flex flex-grow flex-col p-4">
                  <div>
                    <span class="text-xs tracking-widest text-gray-500">not a date</span>
                  </div>
                  <h3 class="mb-4 text-lg">Broken training</h3>
                  <div class="mb-6 text-base text-gray-800">
                    <p>Broken entry</p>
                  </div>
                  <a href="https://helmholtz-metadaten.de/events/broken-training" class="mt-auto hmc-link" aria-label="read more">Read more</a>
                </div>
              </div>
            </div>
          </main>
        </body>
      </html>
    HTML

    ingestor.stub(:open_url, StringIO.new(html)) do
      ingestor.read('https://helmholtz-metadaten.de/hmc-trainings')
    end

    assert_equal 2, ingestor.events.length

    workshop = ingestor.events.find { |event| event.title == 'Metadata Management in Practice' }
    refute_nil workshop
    assert_equal 'https://helmholtz-metadaten.de/events/metadata-management-practice-training-Apr26', workshop.url
    assert_equal Time.zone.local(2026, 4, 17, 9, 0), workshop.start
    assert_equal Time.zone.local(2026, 4, 17, 12, 30), workshop.end
    assert_equal ['workshops_and_courses'], workshop.event_types
    assert workshop.online
    assert_includes workshop.description, 'metadata management'

    conference = ingestor.events.find { |event| event.title == 'TEACH 5' }
    refute_nil conference
    assert_equal 'https://helmholtz-metadaten.de/events/teach-5', conference.url
    assert_equal Time.zone.local(2025, 9, 29), conference.start
    assert_equal Time.zone.local(2025, 10, 1), conference.end
    assert_equal ['meetings_and_conferences'], conference.event_types
    refute conference.online

    assert_includes ingestor.messages, 'Skipping Helmholtz training due to missing required fields (title/url/start date)'
  end

  test 'ingests events from Helmholtz HMC trainings live page' do
    ingestor = Ingestors::HmcTrainingEventIngestor.new
    source = @content_provider.sources.build(
      url: 'https://helmholtz-metadaten.de/hmc-trainings',
      method: 'hmc_training_event',
      enabled: true
    )

    with_net_connection do
      ingestor.read(source.url)
    end

    assert_operator ingestor.events.length, :>, 0
    assert(ingestor.events.all? { |event| event.title.present? && event.url.present? && event.start.present? })

    known_title = 'TEACH 5'
    known_url = 'https://helmholtz-metadaten.de/events/teach-5'
    known_event = ingestor.events.find { |event| event.title == known_title && event.url == known_url }
    refute_nil known_event

    assert_equal known_title, known_event.title
    assert_equal known_url, known_event.url
    assert_equal Time.zone.parse('2025-09-29'), known_event.start
    assert_equal Time.zone.parse('2025-10-01'), known_event.end
    assert_equal ['meetings_and_conferences'], known_event.event_types
    assert_equal 'Helmholtz Metadata Collaboration', known_event.source
    refute_nil known_event.description
    refute_empty known_event.description
    assert_includes known_event.description, 'fifth edition of the TEACH conference'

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
    assert_equal known_event.event_types, persisted_known.event_types
    assert_equal known_event.source, persisted_known.source
    refute_nil persisted_known.description
    refute_empty persisted_known.description
    assert_includes persisted_known.description, 'fifth edition of the TEACH conference'

    sample = Event.find_by(url: ingestor.events.first.url)
    refute_nil sample
    assert_equal 'Helmholtz Metadata Collaboration', sample.source
  end
end
