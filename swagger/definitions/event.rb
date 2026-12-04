# rubocop:disable all
module Swagger
	def event_definition
		{
			type: 'object',
			properties: {
				id: { type: :integer },
				name: { type: :string }
			}
		}
	end
end
