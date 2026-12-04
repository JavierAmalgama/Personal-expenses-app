class User < ApplicationRecord
    PASSWORD_MIN_LENGTH = 8

    # Rails' validations require a password on every save, which would block updating users created
    # before login existed.
    has_secure_password validations: false

    has_many :refresh_tokens, dependent: :delete_all
    has_many :movements, dependent: :destroy
    has_many :expenses
    has_many :categories, dependent: :destroy
    has_many :events, dependent: :destroy
    has_one :setting, class_name: "UserSetting", dependent: :destroy
    
    validates :name, 
        presence: true
    validates :email, 
        presence: true,
        format: { with: URI::MailTo::EMAIL_REGEXP, message: "Format must be 'algo@otracosa.algomas'. Instead recieved '%{value}'" },
        uniqueness: { case_sensitive: false }
    validates :password, presence: true, on: :create
    validates :password, allow_nil: true, length: {
        minimum: PASSWORD_MIN_LENGTH, maximum: ActiveModel::SecurePassword::MAX_PASSWORD_LENGTH_ALLOWED
    }

    def self.authenticate(email, password)
        user = find_by("LOWER(email) = ?", email.to_s.downcase)
        return user.authenticate(password) if user

        # Hash anyway: answering an unknown email faster than a wrong password reveals which emails exist.
        new(password: password)
        nil
    end
end
