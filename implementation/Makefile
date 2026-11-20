.PHONY: tools validate test entities

tools:
	bash scripts/bootstrap-tools.sh

validate:
	bash scripts/validate.sh

test:
	python3 -m pytest

entities:
	python3 scripts/entity_factory.py validate
