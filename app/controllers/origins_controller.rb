class OriginsController < ApplicationController
  def for_domain
    @domain = Domain.find_by!(domain: params[:domain_name])
    @origins = @domain.origins.order(identifier: :asc)
  end
end
