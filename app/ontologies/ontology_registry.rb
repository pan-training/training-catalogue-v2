module OntologyRegistry
  module_function

  def all
    # Ontologies are `Ontology` subclasses. Make sure they are all autoloaded
    # so that `Ontology.subclasses` also sees them when the application is not
    # eager loaded (e.g. development and test environments).
    Rails.autoloaders.main.eager_load_dir(__dir__)
    Ontology.subclasses.map(&:instance)
  end

  def topics
    all.flat_map { |ontology| ontology.respond_to?(:all_topics) ? ontology.all_topics : [] }.uniq
  end

  def operations
    all.flat_map { |ontology| ontology.respond_to?(:all_operations) ? ontology.all_operations : [] }.uniq
  end

  def lookup_term(uri)
    all.find { |ontology| ontology.term_uri_matches?(uri) }&.lookup(uri)
  end
end
