# frozen_string_literal: true

require 'date'
require 'json'
require 'open-uri'

module Ingestors
  module Concerns
    module ZenodoMaterialMetadata
      private

      def doi_from_url(url)
        url[%r{\Ahttps?://(?:dx\.)?doi\.org/([^?#]+)}i, 1]&.delete_suffix('/')
      end

      def enrich_from_zenodo(material)
        record_id = material.doi.to_s[%r{\A10\.5281/zenodo\.(\d+)\z}i, 1] ||
                    material.url[%r{\Ahttps?://(?:www\.)?zenodo\.org/records?/(\d+)/?(?:[?#]|\z)}i, 1]
        return material unless record_id

        record = fetch_zenodo_record(record_id)
        return material unless record

        metadata = record.fetch('metadata')
        doi = record['doi']
        material.doi = doi if material.doi.blank? && doi.is_a?(String) && doi.present?
        date = zenodo_publication_date(metadata['publication_date'], record_id)
        material.date_published = date if material.date_published.blank? && date
        version = metadata['version']
        material.version = version if material.version.blank? && version.is_a?(String) && version.present?
        licence = zenodo_licence(metadata['license'])
        material.licence = licence if material.licence.blank? && licence

        keywords = Array(metadata['keywords']).grep(String).map(&:squish).reject(&:empty?)
        material.keywords = (Array(material.keywords) + keywords).uniq(&:downcase).first(20)

        authors = merge_zenodo_people(material.authors, metadata['creators'])
        contributors = merge_zenodo_people(material.contributors, metadata['contributors'])
        material.authors = authors if authors.present?
        material.contributors = contributors if contributors.present?
        material
      end

      def fetch_zenodo_record(record_id)
        url = "https://zenodo.org/api/records/#{record_id}"
        response = open_url(url)
        return unless response

        record = JSON.parse(response.read)
        return record if record.is_a?(Hash) && record['metadata'].is_a?(Hash)

        @messages << "Could not enrich material from #{url}: response has no record metadata"
        nil
      rescue JSON::ParserError, OpenURI::HTTPError, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, IOError => e
        @messages << "Could not enrich material from #{url}: #{e.message}"
        nil
      ensure
        response&.close
      end

      def zenodo_publication_date(value, record_id)
        Date.iso8601(value.to_s) if value.present?
      rescue Date::Error
        @messages << "Ignoring invalid publication date on Zenodo record #{record_id}: #{value.inspect}"
        nil
      end

      def zenodo_licence(value)
        id = value['id'] if value.is_a?(Hash)
        return unless id.is_a?(String)

        LicenceDictionary.instance.normalize_id(id.casecmp?('cc-zero') ? 'CC0-1.0' : id)
      end

      def merge_zenodo_people(people, entries)
        zenodo_people = Array(entries).grep(Hash).filter_map do |entry|
          name = entry['name'].to_s.squish
          next if name.blank?

          person = { name: }
          orcid = entry['orcid'].to_s.strip.sub(OrcidValidator::ORCID_DOMAIN_REGEX, '')
          person[:orcid] = orcid if orcid.match?(OrcidValidator::ORCID_ID_REGEX)
          person
        end
        return zenodo_people if people.blank?

        by_name = zenodo_people.group_by { |person| zenodo_name_key(person[:name]) }
        people.map do |person|
          matches = by_name[zenodo_name_key(person[:name])]
          next person unless person[:orcid].blank? && matches&.one? && matches.first[:orcid]

          person.merge(orcid: matches.first[:orcid])
        end
      end

      def zenodo_name_key(name)
        # Zenodo commonly stores personal names as "Family, Given".
        name.split(',', 2).reverse.join(' ').squish.downcase
      end
    end
  end
end
