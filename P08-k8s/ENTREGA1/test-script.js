// Prueba de carga k6 contra la app Flask (asr-flask) desde dentro del clúster.
// Escenario: rampa hasta 150 usuarios virtuales, meseta de 4 minutos y bajada.
import http from 'k6/http';
import { check, sleep } from 'k6';

const BASE_URL = __ENV.BASE_URL || 'http://asr-flask.default.svc.cluster.local';

export const options = {
  stages: [
    { duration: '1m', target: 50 },   // calentamiento
    { duration: '1m', target: 150 },  // subida al pico
    { duration: '4m', target: 150 },  // pico sostenido: HPA y CA/NAP reaccionan
    { duration: '1m', target: 0 },    // bajada
  ],
  thresholds: {
    http_req_failed: ['rate<0.05'],     // menos de un 5% de errores
    http_req_duration: ['p(95)<2000'],  // el 95% de las peticiones en < 2 s
  },
};

// Se ejecuta una vez antes de la prueba: deja unos estudiantes en Redis
export function setup() {
  http.post(`${BASE_URL}/reset`, JSON.stringify({ name: 'k6-seed' }),
    { headers: { 'Content-Type': 'application/json' } });
  for (const name of ['Alice', 'Bob', 'Carol', 'Dave']) {
    http.post(`${BASE_URL}/`, JSON.stringify({ name }),
      { headers: { 'Content-Type': 'application/json' } });
  }
}

export default function () {
  const res = http.get(`${BASE_URL}/`);
  check(res, {
    'status 200': (r) => r.status === 200,
    'devuelve la lista de estudiantes': (r) => r.body && r.body.includes('Alice'),
  });
  sleep(0.1);
}
