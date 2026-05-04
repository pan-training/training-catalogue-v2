# TeSS Ingestor – File Templates

## lib/ingestors/<key>_ingestor.rb

```ruby
require 'nokogiri'
require 'open-uri'

module Ingestors
  class MySourceEventIngestor < Ingestor
    ROOT_URL = 'https://example.com'.freeze
    EVENTS_PATH = '/events'.freeze

    def self.config
      {
        key: 'my_source_event',
        title: 'My Source Events',
        category: :events,   # or :materials
        user_agent: 'TeSS Bot'
      }
    end

    def read(url)
      page_url = url.presence || "#{ROOT_URL}#{EVENTS_PATH}"

      begin
        process_page(page_url)
      rescue Exception => e
        @messages << "#{self.class.name} failed with: #{e.message}"
      end

      nil
    end

    private

    def process_page(url)
      doc = Nokogiri::HTML5.parse(open_url(url, raise: true))
      doc.css('REPEATING_SELECTOR').each do |node|
        event = build_event(node)
        add_event(event) if event   # use add_material for materials
      rescue StandardError => e
        @messages << "Failed to parse MySource block: #{e.message}"
      end
    end

    def build_event(node)
      title = node.at_css('TITLE_SELECTOR')&.text&.squish
      link  = node.at_css('LINK_SELECTOR')&.[]('href')

      if title.blank? || link.blank?
        @messages << 'Skipping MySource entry due to missing required fields'
        return nil
      end

      OpenStruct.new(
        title:,
        url: link,
        # ... all required fields for the category ...
        # Events often need start/end and may use source.
        # Materials commonly just need title/url/description.
      )
    end
  end
end
```

## test/unit/ingestors/<key>_ingestor_test.rb

```ruby
require 'test_helper'
require 'stringio'

class MySourceEventIngestorTest < ActiveSupport::TestCase
  setup do
    @user = users(:regular_user)
    @content_provider = content_providers(:another_portal_provider)
    mock_timezone
  end

  teardown do
    reset_timezone
  end

  test 'parses MySource cards' do
    ingestor = Ingestors::MySourceEventIngestor.new

    html = <<~HTML
      <!-- minimal representative cards: normal, broken/missing required field -->
    HTML

    ingestor.stub(:open_url, StringIO.new(html)) do
      ingestor.read('https://example.com/events')
    end

    assert_equal 2, ingestor.events.length
    # ...field assertions...
    assert_includes ingestor.messages, 'Skipping MySource entry due to missing required fields'
  end

  test 'ingests from MySource live page' do
    ingestor = Ingestors::MySourceEventIngestor.new
    source = @content_provider.sources.build(
      url: 'https://example.com/events',
      method: 'my_source_event',
      enabled: true
    )

    with_net_connection { ingestor.read(source.url) }

    assert_operator ingestor.events.length, :>, 0
    assert(ingestor.events.all? { |e| e.title.present? && e.url.present? })

    known_title = 'Known Stable Title'
    known_url   = 'https://example.com/events/known'
    known = ingestor.events.find { |e| e.title == known_title && e.url == known_url }
    refute_nil known

    assert_equal known_title, known.title
    assert_equal known_url,   known.url
    refute_nil   known.description
    assert_includes known.description, 'concrete phrase from live description'

    before_count = Event.count # or Material.count for materials
    ingestor.write(@user, @content_provider)
    assert_operator Event.count - before_count, :>, 0

    persisted = Event.find_by(title: known_title, url: known_url) # or Material.find_by(...)
    refute_nil persisted
    assert_includes persisted.description, 'concrete phrase from live description'
  end
end
```

## Finding a stable known entry for the live test

Run the ingestor live (Rails runner), print title, URL, and description for a few entries, then pick an **archived/past** one that will remain on the page. Use a short, stable phrase from its description for `assert_includes`.

## Optional pan-training-ansible follow-up

When requested, also update the sibling deployment repo at `../pan-training-ansible/`:

- copy the finished scraper into `roles/tess/files/scrapers/`
- add the filename to the `Add custom scrapers` task in `roles/tess/tasks/main.yml`
- add the ingestor class to the `Set list of enabled scrapers` task in `roles/tess/tasks/main.yml`

Keep this separate from the core ingestor implementation unless the user explicitly asks for it.
