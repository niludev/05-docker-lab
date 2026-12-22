FROM python:3.12-slim AS builder

WORKDIR /app

COPY . .

RUN pip wheel --no-deps --wheel-dir /wheels .

FROM python:3.12-slim AS runtime

RUN useradd --system --no-create-home --shell /usr/sbin/nologin appsvc

WORKDIR /app

COPY --from=builder /wheels /wheels

COPY requirements.lock .

RUN pip install -c requirements.lock /wheels/*.whl

COPY alembic.ini .

COPY migrations ./migrations

USER appsvc

CMD ["uvicorn", "app_sample.main:app", "--host", "0.0.0.0", "--port", "8000"]
