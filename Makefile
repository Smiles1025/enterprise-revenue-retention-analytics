PYTHON ?= python
DB_FILE ?= warehouse.duckdb

.PHONY: help data run test clean

help:
	@echo "Available targets:"
	@echo "  make data   - Generate synthetic raw and seed CSV datasets"
	@echo "  make run    - Execute pipeline and enforce data quality gates"
	@echo "  make test   - Run data data generation + full pipeline & DQ checks"
	@echo "  make clean  - Remove generated local DuckDB database and raw/seed CSVs"

data:
	$(PYTHON) scripts/generate_sample_data.py

run:
	$(PYTHON) scripts/run_pipeline_and_dq.py

test: data run

clean:
	rm -f $(DB_FILE)
	rm -rf data/raw/*.csv data/seeds/*.csv