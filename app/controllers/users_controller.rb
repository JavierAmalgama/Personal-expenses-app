class UsersController < ApplicationController
    skip_before_action :validate_token, only: :create

    def create
        user = User.new(user_params)
        user.save!(context: :signup)
        render_created user
    end

    def me
        render_object @logged_user
    end

    def update_me
        verify_current_password! if params.key?(:password)

        User.transaction do
            @logged_user.update!(user_params)
            # A changed password ends every session: if it leaked, the old sessions are the attacker's.
            @logged_user.refresh_tokens.active.update_all(revoked_at: Time.current) if @logged_user.saved_change_to_password_digest?
        end
        render_object @logged_user
    end

    private

    def user_params
        params.permit(:name, :email, :password)
    end

    # A 401 here would make the client drop the session, so a wrong password is a 422. A user who
    # signed up with Google has no current password to give: the access token is the proof.
    def verify_current_password!
        return if @logged_user.password_digest.blank?
        return if @logged_user.authenticate(params[:current_password].to_s)

        raise InvalidParameterError.new("current_password is incorrect", details: { current_password: [ "is incorrect" ] })
    end
end
