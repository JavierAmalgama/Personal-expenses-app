# `email` is what the provider reported when linking; it can drift from the user's own.
class Identity < ApplicationRecord
    belongs_to :user

    validates :provider, presence: true, uniqueness: { scope: :user_id }
    validates :uid, presence: true, uniqueness: { scope: :provider }
end
