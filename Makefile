deploy:
	npm run deploy

local: ## Run the service locally
	AUTHORIZER='$(shell cat service/mocks/authorizer.json)' \
	npm run local
