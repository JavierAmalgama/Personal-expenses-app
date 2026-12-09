# An unverified email could be anyone's: linking it hands over that account, and creating a user
# with it lets the real owner later be linked into an account someone else controls.
class SignInWithOauth
    def self.call(...) = new(...).call

    def initialize(auth)
        @auth = auth
    end

    def call
        User.transaction do
            identity = Identity.find_by(provider: provider, uid: uid)
            next identity.user if identity

            raise email_not_verified unless email_verified?

            user = User.find_by_email(email) || User.new(name: name, email: email)

            user.identities.build(provider: provider, uid: uid, email: email)
            user.save!
            user
        end
    end

    private

    def provider = @auth.provider.to_s
    def uid = @auth.uid.to_s

    # The Google strategy blanks `email` when it is not verified; `unverified_email` always has it.
    def email = @auth.info.email.presence || @auth.info.unverified_email

    def email_verified? = ActiveModel::Type::Boolean.new.cast(@auth.info.email_verified) == true

    # info.name would fall back to the email on its own.
    def name = @auth.info[:name].presence || email.to_s.split("@").first

    def email_not_verified
        ApiError.new("Google has not verified this email",
            code: :email_not_verified, status: :conflict)
    end
end
