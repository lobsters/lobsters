class Mod::DomainsController < Mod::ModController
  before_action :find_or_initialize_domain, only: [:edit, :update, :destroy]

  def create
    @domain = Domain.new(domain_name: params[:new_domain])
    @domain.selector = domain_params[:selector]
    @domain.replacement = domain_params[:replacement]

    if @domain.save
      flash[:success] = "Domain created"
      redirect_to edit_mod_domain_path(@domain)
    else
      render :edit
    end
  end

  def edit
    @title = "Edit Domain #{params[:domain_name]}"
    @title_h1 = false
  end

  def update
    if @domain.update(domain_params)
      flash[:success] = "Domain edited"
      redirect_to edit_mod_domain_path(@domain)
    else
      render :edit
    end
  end

  def destroy
    @domain.destroy!
    flash[:success] = "Domain deleted"
    redirect_to edit_mod_domain_path(@domain)
  end

  private

  def domain_params
    params.require(:domain).permit(:selector, :replacement)
  end

  def find_or_initialize_domain
    @domain = Domain.find_or_initialize_by(domain_name: params[:domain_name])
  end
end
