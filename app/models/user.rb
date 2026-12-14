class User < ApplicationRecord
    PASSWORD_MIN_LENGTH = 8

    # Rails' validations require a password on every save, which would block updating users created
    # before login existed.
    has_secure_password validations: false

    has_many :refresh_tokens, dependent: :delete_all
    has_many :identities, dependent: :delete_all
    has_many :oauth_handoff_codes, dependent: :delete_all
    has_many :movements, dependent: :destroy
    has_many :expenses
    has_many :categories, dependent: :destroy
    has_many :events, dependent: :destroy
    has_one :setting, class_name: "UserSetting", dependent: :destroy
    has_many :monthly_stats
    has_many :monthly_summaries
    
    validates :name, 
        presence: true
    validates :email, 
        presence: true,
        format: { with: URI::MailTo::EMAIL_REGEXP, message: "Format must be 'algo@otracosa.algomas'. Instead recieved '%{value}'" },
        uniqueness: { case_sensitive: false }
    # Only the email/password signup needs one: a user who signs up through Google has none.
    validates :password, presence: true, on: :signup
    validates :password, allow_nil: true, length: {
        minimum: PASSWORD_MIN_LENGTH, maximum: ActiveModel::SecurePassword::MAX_PASSWORD_LENGTH_ALLOWED
    }

    def self.authenticate(email, password)
        user = find_by_email(email)
        return user.authenticate(password) if user&.password_digest.present?

        # Hash anyway: answering an unknown email (or a Google-only account) faster than a wrong
        # password reveals which emails exist.
        new(password: password)
        nil
    end

    def self.find_by_email(email)
        find_by("LOWER(email) = ?", email.to_s.downcase)
    end
end
