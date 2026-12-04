# aws-serverless-pipeline

[![CI](https://github.com/jaiderandresgarciagarcia-blip/aws-serverless-pipeline/actions/workflows/ci.yml/badge.svg)](https://github.com/jaiderandresgarciagarcia-blip/aws-serverless-pipeline/actions/workflows/ci.yml)

Pipeline serverless que alimenta la tabla Iceberg de [aws-iceberg-lakehouse](https://github.com/jaiderandresgarciagarcia-blip/aws-iceberg-lakehouse): cada mes de NYC Taxi que llega a `incoming/` se limpia con Glue, se carga con Athena y se archiva. Si algo falla, llega un correo.

## Arquitectura

```mermaid
flowchart LR
    S3[(S3 raw<br/>incoming/)] -- Object Created --> EB[EventBridge]
    CRON[EventBridge Scheduler<br/>diario] --> SFN
    EB --> SFN{{Step Functions}}
    SFN --> L[Lambda<br/>list_pending]
    SFN --> G[Glue Python Shell<br/>clean_trips]
    G --> CUR[(S3 lake<br/>curated/current/)]
    SFN --> A[Athena<br/>INSERT INTO trips]
    CUR --> A
    A --> ICE[(Iceberg trips)]
    SFN --> ARC[(raw processed/ o rejected/)]
    SFN -. FAILED / TIMED_OUT / ABORTED .-> R[Regla EventBridge] --> SNS[SNS correo]
```

```mermaid
stateDiagram-v2
    [*] --> ListPending
    ListPending --> ProcessFiles
    state ProcessFiles {
        [*] --> CleanWithGlue
        CleanWithGlue --> LoadToIceberg
        CleanWithGlue --> MoveToRejected: error
        LoadToIceberg --> CopyToProcessed
        CopyToProcessed --> DeleteIncoming
        MoveToRejected --> DeleteRejected
        DeleteRejected --> FileRejected
    }
    ProcessFiles --> [*]
```

- **Disparo**: un archivo nuevo en `incoming/` arranca una ejecución con esa key. El cron diario arranca otra sin keys y `list_pending` lista lo que haya quedado en `incoming/` (respaldo por si se pierde un evento).
- **Map con `MaxConcurrency: 1`**: un archivo a la vez, porque todos escriben en la misma tabla Iceberg y en `curated/current/`.
- **Sin Lambdas de más**: Glue, Athena y S3 se llaman con las integraciones nativas de Step Functions (`.sync` y `aws-sdk`).
- **Reintentos**: Lambda y Athena por errores transitorios; Glue por `ConcurrentRunsExceeded` con espera de 30 s.
- **Errores**: si Glue no puede limpiar el archivo, va a `rejected/` y la ejecución falla. Si falla Athena, el archivo se queda en `incoming/` y el cron lo vuelve a intentar. En los dos casos la regla de EventBridge avisa por SNS.
- **Terraform**: reutiliza `lambda_function`, `step_function` e `iam_role` de [aws-terraform-data-platform](https://github.com/jaiderandresgarciagarcia-blip/aws-terraform-data-platform) `v1.0.0`. Los buckets, la base de Glue y el workgroup son los del proyecto #2 (mismos nombres por ambiente).

## Limpieza (Glue)

`glue/clean_trips.py` valida columnas, se queda con los viajes del mes del archivo, quita totales negativos y duplicados. Con febrero de 2024 en local:

| Filas de entrada | Total negativo | Fuera del mes | Filas curadas | Tiempo |
|---:|---:|---:|---:|---:|
| 3.007.526 | 36.080 | 15 | 2.971.431 | 2,2 s |

## Cómo correrlo

```bash
pip install -r requirements.txt
pytest -q
```

En AWS, después de desplegar el proyecto #2 en el mismo ambiente:

```bash
cd envs/dev
cp backend.hcl.example backend.hcl
terraform init -backend-config=backend.hcl
terraform apply -var='alert_emails=["tu@correo.com"]'

aws s3 cp yellow_tripdata_2024-04.parquet s3://lakehouse-dev-raw-<ACCOUNT_ID>/incoming/
```

Para destruir: `terraform destroy` en el ambiente. Los datos quedan en los buckets del #2.

## Ramas

`feature/*` → `dev` → `qa` → `main`, con PR y CI (pytest + `terraform validate` de los tres ambientes).

---

**English:** Event-driven pipeline (S3 → EventBridge → Step Functions) with a daily scheduler fallback: Glue Python Shell cleans each monthly NYC taxi file, Athena appends it to the Iceberg table from the lakehouse project, files are archived to `processed/` or `rejected/`, and failed executions alert through EventBridge → SNS.

## Licencia

[MIT](LICENSE)
