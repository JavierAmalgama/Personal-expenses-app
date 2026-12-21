# rubocop:disable all
module Swagger
	def movement_definition
		{
			type: 'object',
			properties: {
				id: { type: :integer },
				kind: { type: :string, enum: [ "income", "expense" ] },
				date: { type: :string, format: :date },
				description: { type: :string },
				amount: { type: :string, example: "1500.50" },
				currency: { type: :string, example: "ARS" },
				category_id: { type: :integer, nullable: true },
				category: { type: :string, nullable: true, description: "Name of the root category (read only)" },
				subcategory: { type: :string, nullable: true, description: "Name of the subcategory, if any (read only)" },
				event_id: { type: :integer, nullable: true },
				event: {
					type: :object,
					nullable: true,
					description: "The event the movement belongs to (read only)",
					properties: { id: { type: :integer }, name: { type: :string } }
				},
				payment_method: {
					type: :string,
					nullable: true,
					enum: [ "cash", "debit_card", "credit_card", "transfer", "other", nil ]
				},
				credit_card: {
					type: :string,
					nullable: true,
					description: "Required when payment_method is credit_card, null otherwise",
					enum: [ "visa", "amex", "mercado_pago", "other", nil ]
				},
				beneficiary: { type: :string, nullable: true },
				notes: { type: :string, nullable: true },
				shared: { type: :boolean },
				reimbursed_amount: {
					type: :string,
					example: "0.00",
					description: "Only meaningful on expenses: total of the reimbursements that offset it (read only)"
				},
				net_amount: {
					type: :string,
					nullable: true,
					example: "3000.00",
					description: "Only on expenses: what it cost the user, after reimbursements and halved when shared (read only)"
				},
				offset_data: {
					type: :object,
					nullable: true,
					description: "Only on income movements: the reimbursement it applies to an expense movement, event or expense category",
					properties: {
						target_type: { type: :string, enum: [ "movement", "event", "category" ] },
						target_id: { type: :integer },
						amount: { type: :string, example: "5000.00" }
					}
				}
			}
		}
	end
end
