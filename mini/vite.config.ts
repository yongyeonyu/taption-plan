import react from '@vitejs/plugin-react';
import { defineConfig } from 'vitest/config';

// CSR 번들만 만든다(검수: SSR 금지). 해시 라우팅이라 base는 상대 경로.
export default defineConfig({
  base: './',
  plugins: [react()],
  build: { outDir: 'dist', sourcemap: false },
  test: { environment: 'node', include: ['test/**/*.test.ts'] },
});
