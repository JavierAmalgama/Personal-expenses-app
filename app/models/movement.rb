class Movement < ApplicationRecord
    SUPPORTED_CURRENCIES = %w[ARS USD].freeze
    KINDS = { "income" => "Income", "expense" => "Expense" }.freeze

    belongs_to :user
    belongs_to :category, optional: true
    belongs_to :event, optional: true

    enum :payment_method, {
        cash: "cash",
        debit_card: "debit_card",
        credit_card: "credit_card",
        transfer: "transfer",
        other: "other"
    }, prefix: true, validate: { allow_nil: true }
    enum :credit_card, {
        visa: "visa",
        amex: "amex",
        mercado_pago: "mercado_pago",
        other: "other"
    }, prefix: true, validate: { allow_nil: true }

    validates :credit_card, presence: true, if: :payment_method_credit_card?
    validates :credit_card, absence: true, unless: :payment_method_credit_card?

    validates :date, :description, presence: true
    validates :amount,
        presence: true,
        numericality: { greater_than: 0 }
    validates :currency,
        presence: true,
        inclusion: { in: SUPPORTED_CURRENCIES, message: "must be one of: #{SUPPORTED_CURRENCIES.join(', ')}" }

    validate :kind_is_known
    validate :category_is_compatible, if: :category
    validate :event_belongs_to_user, if: :event

    STATS_COLUMNS = %w[id date amount currency type offset_data].freeze

    # Enqueued after the commit, or the worker can read an uncommitted or rolled-back save. Collected on
    # every save because after_commit only sees the last save's changes.
    after_save :remember_stats_months, if: -> { saved_changes.keys.intersect?(STATS_COLUMNS) }
    after_destroy :remember_stats_months
    after_commit :enqueue_monthly_stats
    after_rollback { @stats_months = nil }

    scope :in_month, ->(date) { where(date: date.beginning_of_month..date.end_of_month) }
    scope :with_category, ->(category_id) {
        where(category_id: Category.where(id: category_id).or(Category.where(parent_id: category_id)).select(:id))
    }
    scope :of_kind, ->(kind) { where(type: KINDS.fetch(kind)) }
    # The `?` placeholder quotes the text so it never becomes SQL; sanitize_sql_like escapes % and _ so
    # they match literally instead of acting as LIKE wildcards.
    scope :matching_description, ->(text) { where("movements.description ILIKE ?", "%#{sanitize_sql_like(text)}%") }

    def self.class_for_kind(kind)
        KINDS[kind.to_s]&.constantize
    end

    def kind
        KINDS.key(type)
    end

    private

    def remember_stats_months
        @stats_months = Set.new(@stats_months).merge([ date, *saved_change_to_date ].compact.map(&:beginning_of_month))
    end

    # The movement is already committed: raising here turns a saved movement into a 500 the client retries.
    def enqueue_monthly_stats
        months, @stats_months = @stats_months, nil
        months&.each { |month| RecalculateMonthlyStatsJob.perform_later(user_id, month) }
    rescue RedisClient::Error => e
        Rails.logger.error("Monthly stats not enqueued for user #{user_id}: #{e.class}: #{e.message}")
    end

    def kind_is_known
        errors.add(:kind, "must be one of: #{KINDS.keys.join(', ')}") unless kind
    end

    def category_is_compatible
        errors.add(:category, "must belong to the same user") if category.user_id != user_id
        errors.add(:category, "must have the same kind as the movement") if category.kind != kind
    end

    def event_belongs_to_user
        errors.add(:event, "must belong to the same user") if event.user_id != user_id
    end
end
