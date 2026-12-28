class LoginBannedError < StandardError; end

class LoginDeactivatedError < StandardError; end

class LoginHeldError < StandardError; end

class LoginTOTPFailedError < StandardError; end

class LoginWipedError < StandardError; end

class LoginFailedError < StandardError; end

class LoginPasswordTooLong < StandardError; end

class LoginController < ApplicationController
  before_action :authenticate_user
  before_action :check_for_read_only_mode, except: [:index]
  before_action :require_no_user_or_redirect,
    only: [:index, :login, :forgot_password, :reset_password]
  before_action :show_title_h1
  skip_after_action :clear_session_cookie

  def logout
    if @user
      reset_session
    end

    redirect_to "/"
  end

  def index
    @title = "Login"
    @referer ||= request.referer
  end

  def login
    @title = "Login"
    user = if /@/.match?(params[:email].to_s)
      User.where(email: params[:email]).where.not(state: "system").first
    else
      User.where(username: params[:email]).where.not(state: "system").first
    end

    fail_reason = nil

    begin
      if !user
        raise LoginFailedError
      end

      if user.is_wiped?
        user.report_state_mismatch("LoginController#login", "wiped")
        raise LoginWipedError
      end

      # BCrypt accepts a max of 72 bytes (not characters!), bug #1277
      if params[:password].to_s.bytesize > 72
        raise LoginPasswordTooLong
      end

      if !user.authenticate(params[:password].to_s)
        raise LoginFailedError
      end

      if user.is_banned?
        user.report_state_mismatch("LoginController#login", "banned")
        raise LoginBannedError
      end

      if user.state == "held"
        raise LoginHeldError
      end

      if !user.is_active?
        user.report_state_mismatch("LoginController#login", "deactivated")
        raise LoginDeactivatedError
      end

      # probably should be a job enqueued on creation, but I have planned changes to the 'new' state
      user.update_column(:state, "active") if user.state == "new" && !user.is_new?

      if !user.password_digest.to_s.match(/^\$2a\$#{BCrypt::Engine::DEFAULT_COST}\$/o)
        user.password = user.password_confirmation = params[:password].to_s
        user.save!
      end

      if user.has_2fa? && !Rails.env.development?
        session[:twofa_u] = user.session_token
        return redirect_to "/login/2fa"
      end

      session[:u] = user.session_token

      if (rd = session[:redirect_to]).present?
        session.delete(:redirect_to)
        return redirect_to rd
      elsif params[:referer].present?
        begin
          ru = URI.parse(params[:referer])
          if ru.host == Rails.application.domain
            return redirect_to ru.to_s
          end
        rescue
        end
      end

      return redirect_to "/"
    rescue LoginFailedError
      fail_reason = "Invalid e-mail address and/or password."
    rescue LoginWipedError
      fail_reason = "You deactivated your account before the site changed admins. " \
        "Your email and password hash were wiped for privacy."
    rescue LoginPasswordTooLong
      fail_reason = "BCrypt passwords need to be less than 72 bytes, you'll have to reset to set a shorter one, sorry for the hassle."
    rescue LoginBannedError
      fail_reason = "Your account has been banned. Log: #{user.banned_reason}"
      ModNote.tattle_on_banned_login(user)
    rescue LoginHeldError
      fail_reason = "When you deactivated your account an automated check for heated activity held your account until you talk with an admin, see #{moderators_url}"
      ModNote.tattle_on_held_login(user)
    rescue LoginDeactivatedError
      fail_reason = "You deactivated your account."
      ModNote.tattle_on_deactivated_login(user)
    rescue LoginTOTPFailedError
      fail_reason = "Your TOTP code was invalid."
    end

    flash.now[:error] = fail_reason
    @referer = params[:referer]
    render "index"
  end

  def forgot_password
    @title = "Reset Password"
  end

  def reset_password
    @title = "Reset Password"
    @found_user = User.where("email = ? OR username = ?", params[:email], params[:email]).first

    if !@found_user
      flash.now[:error] = "Unknown e-mail address or username."
      render :forgot_password and return
    end

    if @found_user.is_banned?
      flash.now[:error] = "Your account has been banned. Log: #{@found_user.banned_reason}"
      render :forgot_password and return
    end

    if @found_user.state == "held"
      flash.now[:error] = "When you deactivated your account an automated check for heated activity held your account until you talk with an admin, see #{moderators_url}"
      render :forgot_password and return
    end

    if @found_user.is_wiped?
      flash.now[:error] = "It's not possible to reset your password " \
        "because you deactivated your account before the site changed admins " \
        "and your email address was wiped for privacy."
      render :forgot_password and return
    end

    begin
      @found_user.initiate_password_reset_for_ip(request.remote_ip)
    rescue
      flash.now[:error] = "Our email isn't working, please come ask for help in chat."
      render :forgot_password and return
    end

    flash.now[:success] = "Password reset instructions have been e-mailed to you."
    render "index"
  end

  def set_new_password
    @title = "Set New Password"

    if (m = params[:password_reset_token].to_s.match(/^(\d+)-/)) &&
        (Time.current - Time.zone.at(m[1].to_i)) < 24.hours
      @reset_user = User.where(password_reset_token: params[:password_reset_token].to_s).first
    end

    if @reset_user && !@reset_user.is_banned? && @reset_user.state != "held"
      if request.post? && params[:password].present?
        @reset_user.password = params[:password]
        @reset_user.password_confirmation = params[:password_confirmation]
        @reset_user.password_reset_token = nil
        @reset_user.roll_session_token

        reactivated = false
        if !@reset_user.is_active? && !@reset_user.is_banned?
          @reset_user.deactivated_at = nil
          @reset_user.state = @reset_user.is_new? ? "new" : "active"
          reactivated = true
        end

        if @reset_user.save && @reset_user.is_active?
          if reactivated
            Moderation.create!(
              moderator: nil,
              user: @reset_user,
              action: "reactivated"
            )
          end
          if @reset_user.has_2fa?
            flash[:success] = "Your password has been reset."
            redirect_to "/login"
          else
            session[:u] = @reset_user.session_token
            redirect_to "/"
          end
        else
          flash[:error] = "Could not reset password."
        end
      end
    else
      flash[:error] = "Invalid reset token.  It may have already been " \
        "used or you may have copied it incorrectly."
      redirect_to forgot_password_path
    end
  end

  def twofa
    @title = "Login - Two Factor Authentication"
    if !find_twofa_user
      session.delete(:twofa_u)
      redirect_to "/login"
    end
  end

  def twofa_verify
    @title = "Login - Two Factor Authentication"
    if (tmpu = find_twofa_user) && tmpu.authenticate_totp(params[:totp_code])
      session[:u] = tmpu.session_token
      session.delete(:twofa_u)
      redirect_to "/"
    else
      flash[:error] = "Your TOTP code did not match.  Please try again."
      redirect_to "/login/2fa"
    end
  end

  private

  def find_twofa_user
    if session[:twofa_u].present?
      User.where(session_token: session[:twofa_u]).first
    end
  end
end
