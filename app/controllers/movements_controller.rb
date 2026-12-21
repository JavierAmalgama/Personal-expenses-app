class MovementsController < ApplicationController
    include MonthParam

    def index
        render_collection filtered_movements
    end

    def show
        render_object movement
    end

    def create
        # An unknown kind falls back to the base class, which fails validation along with the other fields.
        klass = Movement.class_for_kind(params[:kind]) || Movement
        render_created klass.create!(movement_params.merge(user: @logged_user))
    end

    def update
        record = params[:kind].present? ? movement.becomes!(movement_class) : movement
        record.update!(movement_params)
        render_object record
    end

    def destroy
        movement.destroy!
        head :no_content
    end

    private

    def movement
        @movement ||= @logged_user.movements.find(params[:id])
    end

    def filtered_movements
        movements = @logged_user.movements.includes(:event, category: :parent).order(date: :desc, id: :desc)
        movements = movements.in_month(parsed_month) if params[:month].present?
        movements = movements.with_category(params[:category_id]) if params[:category_id].present?
        movements = movements.of_kind(validated_kind) if params[:kind].present?
        movements = movements.matching_description(validated_query) if params[:q].present?
        movements
    end

    def validated_kind
        return params[:kind] if Movement::KINDS.key?(params[:kind])

        raise InvalidParameterError.new("kind must be one of: #{Movement::KINDS.keys.join(', ')}",
            details: { kind: params[:kind] })
    end

    def validated_query
        return params[:q] if params[:q].is_a?(String)

        raise InvalidParameterError.new("q must be a text", details: { q: params[:q] })
    end

    def movement_class
        Movement.class_for_kind(validated_kind)
    end

    def movement_params
        params.permit(:date, :description, :amount, :currency, :category_id,
            :event_id, :payment_method, :credit_card, :beneficiary, :notes, :shared,
            offset_data: [ :target_type, :target_id, :amount ])
    end
end
