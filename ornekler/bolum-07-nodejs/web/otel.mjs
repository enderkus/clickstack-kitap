// OpenTelemetry'yi uygulamadan önce başlatır. "node --import ./otel.mjs app.mjs" ile kullanılır.
// 1) ES modüllerinin (import ile yüklenen paketlerin) enstrümante edilebilmesi için yükleyici kancası
import { register } from 'node:module';
register('@opentelemetry/instrumentation/hook.mjs', import.meta.url);
// 2) SDK'yı ve otomatik enstrümantasyonları OTEL_* ortam değişkenlerine göre başlat
await import('@opentelemetry/auto-instrumentations-node/register');
