# rubocop:disable all
module Swagger
	def monthly_stat_definition
		{
			type: 'object',
			properties: {
				month: { type: :string, example: '2026-10' },
				currency: { type: :string, enum: %w[ARS USD] },
				expenses_total: { type: :string, example: '150000.00' },
				reimbursed_total: { type: :string, example: '20000.00', description: 'Reimbursements dated in this month' },
				net_spent: { type: :string, example: '130000.00', description: 'expenses_total - reimbursed_total' },
				income_total: { type: :string, example: '900000.00', description: 'Incomes that are not reimbursements' },
				movements_count: { type: :integer },
				updated_at: { type: :string, format: 'date-time', description: 'When the totals last changed' }
			}
		}
	end
end
