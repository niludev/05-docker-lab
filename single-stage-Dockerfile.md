FROM python:3.12-slim

RUN useradd --system --no-create-home --shell /usr/sbin/nologin appsvc

WORKDIR /app

COPY requirements.lock .

RUN pip install -r requirements.lock

COPY . .

RUN pip install .

USER appsvc

CMD ["uvicorn", "app_sample.main:app", "--host", "0.0.0.0", "--port", "8000"]