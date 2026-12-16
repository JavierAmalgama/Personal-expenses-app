# rubocop:disable all
module Swagger
	def category_total_definition
		{
			type: 'object',
			properties: {
				category_id: { type: :integer, nullable: true, description: 'Root category; null groups the expenses without category' },
				category: { type: :string, nullable: true, example: 'Vivienda' },
				currency: { type: :string, enum: %w[ARS USD] },
				expenses_total: { type: :string, example: '150000.00', description: 'Includes the expenses of its subcategories' },
				movements_count: { type: :integer }
			}
		}
	end
end
