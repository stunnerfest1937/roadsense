FROM python:3.11-slim
WORKDIR /srv
COPY requirements.txt .
# scikit-learn and pandas are only needed to train; skip them in the server image
RUN grep -v -E "scikit-learn|pandas|joblib|pytest|^#" requirements.txt > req-server.txt \
    && pip install --no-cache-dir -r req-server.txt
COPY app ./app
# Mount a persistent disk at /data so the database survives restarts
ENV DB_PATH=/data/roadsense.db
RUN mkdir -p /data
EXPOSE 8000
CMD ["sh", "-c", "uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000}"]
