// Constant-rate flag evaluations against one region.
//   BASE_URL=http://<alb> RATE=2000 DURATION=60s SUMMARY_FILE=/tmp/s.json k6 run loadtest/k6.js
// Reads only: 50 flags (lt-0..lt-49, seeded by loadtest/seed.sh) x 100k random users,
// so nearly every request is a Redis hit, like a real flag service.
import http from 'k6/http';
import { check } from 'k6';

const RATE = parseInt(__ENV.RATE || '500');

export const options = {
  discardResponseBodies: true,
  summaryTrendStats: ['avg', 'p(50)', 'p(95)', 'p(99)', 'max'],
  scenarios: {
    evaluate: {
      executor: 'constant-arrival-rate',
      rate: RATE,
      timeUnit: '1s',
      duration: __ENV.DURATION || '60s',
      preAllocatedVUs: Math.min(Math.max(RATE / 2, 50), 3000),
      maxVUs: Math.max(RATE * 2, 200),
    },
  },
};

export default function () {
  const flag = `lt-${Math.floor(Math.random() * 50)}`;
  const user = `user-${Math.floor(Math.random() * 100000)}`;
  const res = http.get(`${__ENV.BASE_URL}/flags/${flag}/evaluate?user=${user}`,
    { tags: { name: 'evaluate' }, timeout: '5s' });
  check(res, { 'status 200': (r) => r.status === 200 });
}

export function handleSummary(data) {
  const out = {};
  if (__ENV.SUMMARY_FILE) out[__ENV.SUMMARY_FILE] = JSON.stringify(data);
  return out;
}
