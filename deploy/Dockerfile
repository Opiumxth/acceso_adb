# Imagen del panel web (la usa docker-compose.yml). NO PROBADA: no se ha
# construido todavia. Se construye desde la raiz del repositorio.
FROM python:3.12-slim

WORKDIR /app
COPY deploy/requirements-servidor.txt .
RUN pip install --no-cache-dir -r requirements-servidor.txt

# solo el codigo: .env y datos/ nunca entran a la imagen (ver .dockerignore)
COPY src ./src

RUN useradd --system --no-create-home panel
USER panel

EXPOSE 8000
CMD ["gunicorn", "--chdir", "src", "--bind", "0.0.0.0:8000", "--workers", "2", "app:app"]
