class OriginsController < ApplicationController
  def for_domain_name
    @domain_name = params[:domain_name].downcase
    @origins = Origin.where(domain_name: @domain_name).order(identifier: :asc)
    raise ActiveRecord::RecordNotFound if @origins.empty?
    @title = "Origins of #{@domain_name}"
  end
end
