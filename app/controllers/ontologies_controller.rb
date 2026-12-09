# The controller for actions related to ontology autocompletion terms.
class OntologiesController < ApplicationController

  skip_before_action :authenticate_user!, :authenticate_user_from_token!

  def terms
    list(OntologyRegistry.topics + OntologyRegistry.operations)
  end

  def operations
    list(OntologyRegistry.operations)
  end

  def topics
    list(OntologyRegistry.topics)
  end

  def tag_destination
    term = OntologyRegistry.lookup_term(params.expect(:uri).to_s)

    if term && OntologyRegistry.topics.include?(term)
      render json: { kind: 'topic', preferred_label: term.preferred_label }
    elsif term && OntologyRegistry.operations.include?(term)
      render json: { kind: 'operation', preferred_label: term.preferred_label }
    else
      render json: { kind: 'keyword' }
    end
  end

  private

  def list(terms)
    @terms = terms

    if filter_param
      @terms = @terms.select { |t| t.preferred_label.downcase.start_with?(filter_param.downcase) }
    end

    render 'ontologies/index', format: :json
  end

  def filter_param
    if params[:filter].present?
      params[:filter]
    elsif params[:q].present?
      params[:q].chomp('*') # Chop off the * appended automatically by the autocompleter
    end
  end

end
