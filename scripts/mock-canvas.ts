// Runs the fake Canvas API so you can try the app without a real account:
//   npm run mock:canvas
//   CANVAS_DEV_BASE_URL=http://127.0.0.1:4010 CANVAS_DEV_TOKEN=mock-token npm run dev

import { MOCK_TOKEN, startMockCanvas } from './mock-canvas-server'

const port = Number(process.env.PORT ?? 4010)

startMockCanvas(port).then(({ baseUrl }) => {
  console.log(`Mock Canvas running at ${baseUrl}`)
  console.log(`Token: ${MOCK_TOKEN}`)
})
