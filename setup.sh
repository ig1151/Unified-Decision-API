#!/bin/bash
set -e

mkdir -p src/{routes,middleware,services,types}

cat > package.json << 'EOF'
{
  "name": "unified-decision-api",
  "version": "1.0.0",
  "description": "One API call that combines market signals, news impact and portfolio analysis into a single actionable decision for trading bots and AI agents.",
  "main": "dist/index.js",
  "scripts": {
    "dev": "ts-node-dev --respawn --transpile-only src/index.ts",
    "build": "tsc",
    "start": "node dist/index.js"
  },
  "dependencies": {
    "@anthropic-ai/sdk": "^0.20.0",
    "axios": "^1.6.0",
    "compression": "^1.7.4",
    "cors": "^2.8.5",
    "dotenv": "^16.3.1",
    "express": "^4.18.2",
    "express-rate-limit": "^7.1.5",
    "helmet": "^7.1.0",
    "joi": "^17.11.0"
  },
  "devDependencies": {
    "@types/compression": "^1.7.5",
    "@types/cors": "^2.8.17",
    "@types/express": "^4.17.21",
    "@types/node": "^20.10.0",
    "ts-node-dev": "^2.0.0",
    "typescript": "^5.3.2"
  }
}
EOF

cat > tsconfig.json << 'EOF'
{
  "compilerOptions": {
    "target": "ES2020",
    "module": "commonjs",
    "outDir": "./dist",
    "rootDir": "./src",
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "forceConsistentCasingInFileNames": true,
    "resolveJsonModule": true
  },
  "include": ["src/**/*"],
  "exclude": ["node_modules", "dist"]
}
EOF

cat > render.yaml << 'EOF'
services:
  - type: web
    name: unified-decision-api
    env: node
    buildCommand: npm install && npm run build
    startCommand: node dist/index.js
    healthCheckPath: /v1/health
    envVars:
      - key: NODE_ENV
        value: production
      - key: ANTHROPIC_API_KEY
        sync: false
      - key: MARKET_SIGNAL_API_URL
        value: https://market-signal-api-iu2o.onrender.com
      - key: NEWS_IMPACT_API_URL
        value: https://crypto-news-impact-api.onrender.com
      - key: PORTFOLIO_REBALANCE_API_URL
        value: https://portfolio-rebalance-api.onrender.com
EOF

cat > .gitignore << 'EOF'
node_modules/
dist/
.env
*.log
EOF

cat > .env << 'EOF'
PORT=3000
ANTHROPIC_API_KEY=your_key_here
MARKET_SIGNAL_API_URL=https://market-signal-api-iu2o.onrender.com
NEWS_IMPACT_API_URL=https://crypto-news-impact-api.onrender.com
PORTFOLIO_REBALANCE_API_URL=https://portfolio-rebalance-api.onrender.com
EOF

cat > src/types/index.ts << 'EOF'
export interface PortfolioAsset {
  asset: string;
  value: number;
}

export interface NewsArticle {
  title: string;
  source?: string;
  published_at?: string;
  body?: string;
}

export interface DecideRequest {
  portfolio: PortfolioAsset[];
  risk_tolerance: 'low' | 'medium' | 'high';
  news?: NewsArticle[];
  primary_asset?: string;
}

export interface MarketContext {
  asset: string;
  decision: string;
  confidence: number;
  risk: string;
  trend: string;
  momentum: string;
  factors: Record<string, any>;
}

export interface NewsContext {
  sentiment: string;
  impact_score: number;
  action_bias: string;
  confidence: number;
  event_type: string;
  drivers: string[];
  risk_warning: string | null;
}

export interface PortfolioContext {
  health_score: number;
  rebalance_score: number;
  trigger: boolean;
  current_allocations: Record<string, number>;
  target_allocations: Record<string, number>;
  actions: any[];
}

export interface DecideAction {
  asset: string;
  action: 'buy' | 'sell' | 'hold' | 'watch';
  amount_usd?: number;
  reason: string;
  priority: 'high' | 'medium' | 'low';
}

export interface DecideResponse {
  primary_asset: string;
  final_decision: string;
  confidence: number;
  urgency: 'high' | 'medium' | 'low';
  summary: string;
  market_context: MarketContext | null;
  news_context: NewsContext | null;
  portfolio_context: PortfolioContext | null;
  actions: DecideAction[];
  signals_used: string[];
  analyzedAt: string;
}
EOF

cat > src/middleware/logger.ts << 'EOF'
export const logger = {
  info: (obj: unknown, msg?: string) =>
    console.log(JSON.stringify({ level: 'info', ...(typeof obj === 'object' ? obj : { data: obj }), msg })),
  warn: (obj: unknown, msg?: string) =>
    console.warn(JSON.stringify({ level: 'warn', ...(typeof obj === 'object' ? obj : { data: obj }), msg })),
  error: (obj: unknown, msg?: string) =>
    console.error(JSON.stringify({ level: 'error', ...(typeof obj === 'object' ? obj : { data: obj }), msg })),
};
EOF

cat > src/middleware/requestLogger.ts << 'EOF'
import { Request, Response, NextFunction } from 'express';
import { logger } from './logger';

export function requestLogger(req: Request, res: Response, next: NextFunction): void {
  const start = Date.now();
  res.on('finish', () => {
    logger.info({ method: req.method, path: req.path, status: res.statusCode, ms: Date.now() - start });
  });
  next();
}
EOF

cat > src/middleware/rateLimiter.ts << 'EOF'
import rateLimit from 'express-rate-limit';

export const rateLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 100,
  standardHeaders: true,
  legacyHeaders: false,
  message: {
    error: 'Too many requests',
    message: 'Rate limit exceeded. Max 100 requests per 15 minutes.'
  }
});
EOF

cat > src/services/dataFetcher.ts << 'EOF'
import axios from 'axios';
import { PortfolioAsset, NewsArticle, MarketContext, NewsContext, PortfolioContext } from '../types';

export async function fetchMarketSignal(asset: string): Promise<MarketContext | null> {
  try {
    const url = process.env.MARKET_SIGNAL_API_URL;
    const response = await axios.get(`${url}/v1/signal/${asset}`, { timeout: 15000 });
    const d = response.data;
    return {
      asset: d.asset,
      decision: d.decision,
      confidence: d.confidence,
      risk: d.risk,
      trend: d.trend,
      momentum: d.momentum,
      factors: d.factors
    };
  } catch (err) {
    logger.warn({ asset }, 'Market signal fetch failed');
    return null;
  }
}

export async function fetchNewsImpact(asset: string, articles: NewsArticle[]): Promise<NewsContext | null> {
  try {
    const url = process.env.NEWS_IMPACT_API_URL;
    const response = await axios.post(`${url}/v1/news-impact`, {
      asset,
      articles
    }, { timeout: 20000 });
    const d = response.data;
    return {
      sentiment: d.sentiment,
      impact_score: d.impact_score,
      action_bias: d.action_bias,
      confidence: d.confidence,
      event_type: d.event_type,
      drivers: d.drivers,
      risk_warning: d.risk_warning
    };
  } catch (err) {
    logger.warn({ asset }, 'News impact fetch failed');
    return null;
  }
}

export async function fetchPortfolioRebalance(
  portfolio: PortfolioAsset[],
  riskTolerance: string
): Promise<PortfolioContext | null> {
  try {
    const url = process.env.PORTFOLIO_REBALANCE_API_URL;
    const response = await axios.post(`${url}/v1/rebalance`, {
      portfolio,
      strategy: 'risk_adjusted',
      risk_tolerance: riskTolerance,
      cash_buffer: 0.05
    }, { timeout: 20000 });
    const d = response.data;
    return {
      health_score: d.portfolio_health?.score ?? 50,
      rebalance_score: d.summary?.rebalance_score ?? 0,
      trigger: d.summary?.trigger ?? false,
      current_allocations: d.current_allocations,
      target_allocations: d.target_allocations,
      actions: d.actions
    };
  } catch (err) {
    logger.warn({}, 'Portfolio rebalance fetch failed');
    return null;
  }
}

import { logger } from '../middleware/logger';
EOF

cat > src/services/decisionEngine.ts << 'EOF'
import Anthropic from '@anthropic-ai/sdk';
import { DecideRequest, DecideResponse, DecideAction, MarketContext, NewsContext, PortfolioContext } from '../types';

const client = new Anthropic();

export async function buildDecision(
  request: DecideRequest,
  primaryAsset: string,
  market: MarketContext | null,
  news: NewsContext | null,
  portfolio: PortfolioContext | null
): Promise<DecideResponse> {
  const signalsUsed: string[] = [];
  if (market) signalsUsed.push('market_signal');
  if (news) signalsUsed.push('news_impact');
  if (portfolio) signalsUsed.push('portfolio_rebalance');

  const prompt = `You are a unified trading decision engine. Combine all available signals and generate a final actionable decision.

Asset: ${primaryAsset}
Risk tolerance: ${request.risk_tolerance}
Portfolio value: $${request.portfolio.reduce((s, p) => s + p.value, 0)}

Market signal: ${market ? JSON.stringify(market) : 'unavailable'}
News impact: ${news ? JSON.stringify(news) : 'unavailable'}
Portfolio context: ${portfolio ? JSON.stringify({ health_score: portfolio.health_score, rebalance_score: portfolio.rebalance_score, trigger: portfolio.trigger, current_allocations: portfolio.current_allocations, target_allocations: portfolio.target_allocations }) : 'unavailable'}

Return ONLY valid JSON:
{
  "final_decision": "short snake_case decision e.g. buy_and_rebalance, hold_and_monitor, reduce_and_rebalance, strong_buy, avoid",
  "confidence": number 0-1,
  "urgency": "high" | "medium" | "low",
  "summary": "2-3 sentence plain-English summary of what to do and why",
  "actions": [
    {
      "asset": "TICKER",
      "action": "buy" | "sell" | "hold" | "watch",
      "amount_usd": number or null,
      "reason": "one sentence",
      "priority": "high" | "medium" | "low"
    }
  ]
}

Rules:
- Combine all signals holistically — if news is bearish but market is bullish, reflect the conflict in confidence
- If portfolio trigger is true, always include rebalance actions
- urgency high = act now, medium = act today, low = monitor
- Return ONLY JSON`;

  const message = await client.messages.create({
    model: 'claude-sonnet-4-20250514',
    max_tokens: 1024,
    messages: [{ role: 'user', content: prompt }]
  });

  const content = message.content[0];
  if (content.type !== 'text') throw new Error('Unexpected response from Claude');
  const text = content.text.trim().replace(/```json|```/g, '').trim();
  const parsed = JSON.parse(text);

  return {
    primary_asset: primaryAsset,
    final_decision: parsed.final_decision,
    confidence: parsed.confidence,
    urgency: parsed.urgency,
    summary: parsed.summary,
    market_context: market,
    news_context: news,
    portfolio_context: portfolio,
    actions: parsed.actions ?? [],
    signals_used: signalsUsed,
    analyzedAt: new Date().toISOString()
  };
}
EOF

cat > src/routes/decide.ts << 'EOF'
import { Router, Request, Response } from 'express';
import Joi from 'joi';
import { fetchMarketSignal, fetchNewsImpact, fetchPortfolioRebalance } from '../services/dataFetcher';
import { buildDecision } from '../services/decisionEngine';
import { logger } from '../middleware/logger';

const router = Router();

const schema = Joi.object({
  portfolio: Joi.array().items(
    Joi.object({
      asset: Joi.string().min(1).max(20).required(),
      value: Joi.number().min(0).required()
    })
  ).min(1).max(20).required(),
  risk_tolerance: Joi.string().valid('low', 'medium', 'high').required(),
  news: Joi.array().items(
    Joi.object({
      title: Joi.string().required(),
      source: Joi.string().optional(),
      published_at: Joi.string().optional(),
      body: Joi.string().optional()
    })
  ).max(10).optional(),
  primary_asset: Joi.string().min(1).max(20).optional()
});

router.post('/', async (req: Request, res: Response): Promise<void> => {
  const { error, value } = schema.validate(req.body);
  if (error) {
    res.status(400).json({ error: 'Invalid request', message: error.details[0].message });
    return;
  }

  try {
    const portfolio = value.portfolio.map((p: any) => ({
      asset: p.asset.toUpperCase(),
      value: p.value
    }));

    // Primary asset = explicitly set, or largest holding
    const primaryAsset = value.primary_asset?.toUpperCase() ??
      portfolio.reduce((a: any, b: any) => a.value > b.value ? a : b).asset;

    // Fetch all signals in parallel
    const [market, news, portfolioCtx] = await Promise.all([
      fetchMarketSignal(primaryAsset),
      value.news && value.news.length > 0
        ? fetchNewsImpact(primaryAsset, value.news)
        : Promise.resolve(null),
      fetchPortfolioRebalance(portfolio, value.risk_tolerance)
    ]);

    const result = await buildDecision(value, primaryAsset, market, news, portfolioCtx);
    res.json(result);
  } catch (err: any) {
    const msg: string = err.message || 'Unknown error';
    logger.error({ msg }, 'Decision error');
    res.status(500).json({ error: 'Internal server error', message: msg });
  }
});

export default router;
EOF

cat > src/routes/health.ts << 'EOF'
import { Router, Request, Response } from 'express';
const router = Router();

router.get('/', (_req: Request, res: Response) => {
  res.json({
    status: 'ok',
    service: 'unified-decision-api',
    version: '1.0.0',
    uptime: Math.floor(process.uptime()),
    timestamp: new Date().toISOString()
  });
});

export default router;
EOF

cat > src/routes/docs.ts << 'EOF'
import { Router, Request, Response } from 'express';
const router = Router();

router.get('/', (_req: Request, res: Response) => {
  res.json({
    service: 'Unified Decision API',
    version: '1.0.0',
    description: 'One API call that combines market signals, news impact and portfolio analysis into a single actionable decision for trading bots and AI agents.',
    endpoints: [
      { method: 'POST', path: '/v1/decide', description: 'Get a unified decision combining market signals, news impact and portfolio analysis' },
      { method: 'GET', path: '/v1/health', description: 'Health check' },
      { method: 'GET', path: '/docs', description: 'Documentation' },
      { method: 'GET', path: '/openapi.json', description: 'OpenAPI spec' }
    ],
    signals: {
      market_signal: 'RSI, MACD, moving averages, volume analysis',
      news_impact: 'Sentiment, impact score, action bias, drivers',
      portfolio_rebalance: 'Health score, drift, rebalance trigger, actions'
    },
    example: {
      portfolio: [
        { asset: 'BTC', value: 6000 },
        { asset: 'ETH', value: 3000 }
      ],
      risk_tolerance: 'medium',
      news: [
        { title: 'SEC moves closer to Bitcoin ETF approval', source: 'CoinDesk' }
      ]
    }
  });
});

export default router;
EOF

cat > src/routes/openapi.ts << 'EOF'
import { Router, Request, Response } from 'express';
const router = Router();

router.get('/', (_req: Request, res: Response) => {
  res.json({
    openapi: '3.0.0',
    info: { title: 'Unified Decision API', version: '1.0.0', description: 'One API call combining market signals, news impact and portfolio analysis into a single actionable decision' },
    servers: [{ url: 'https://unified-decision-api.onrender.com' }],
    paths: {
      '/v1/decide': {
        post: {
          summary: 'Get unified trading decision',
          requestBody: {
            required: true,
            content: {
              'application/json': {
                schema: {
                  type: 'object',
                  required: ['portfolio', 'risk_tolerance'],
                  properties: {
                    portfolio: { type: 'array', items: { type: 'object', properties: { asset: { type: 'string' }, value: { type: 'number' } } } },
                    risk_tolerance: { type: 'string', enum: ['low', 'medium', 'high'] },
                    news: { type: 'array', items: { type: 'object' } },
                    primary_asset: { type: 'string', example: 'BTC' }
                  }
                }
              }
            }
          },
          responses: {
            '200': { description: 'Unified decision response' },
            '400': { description: 'Invalid request' },
            '500': { description: 'Server error' }
          }
        }
      },
      '/v1/health': {
        get: { summary: 'Health check', responses: { '200': { description: 'OK' } } }
      }
    }
  });
});

export default router;
EOF

cat > src/index.ts << 'EOF'
import 'dotenv/config';
import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import compression from 'compression';
import { requestLogger } from './middleware/requestLogger';
import { rateLimiter } from './middleware/rateLimiter';
import decideRouter from './routes/decide';
import healthRouter from './routes/health';
import docsRouter from './routes/docs';
import openapiRouter from './routes/openapi';

const app = express();
const PORT = process.env.PORT || 3000;

app.use(helmet());
app.use(cors());
app.use(compression());
app.use(express.json());
app.use(requestLogger);
app.use(rateLimiter);

app.use('/v1/health', healthRouter);
app.use('/v1/decide', decideRouter);
app.use('/docs', docsRouter);
app.use('/openapi.json', openapiRouter);

app.get('/', (_req, res) => {
  res.json({
    service: 'Unified Decision API',
    version: '1.0.0',
    docs: '/docs',
    health: '/v1/health',
    example: 'POST /v1/decide'
  });
});

app.use((_req, res) => {
  res.status(404).json({ error: 'Not found' });
});

app.listen(PORT, () => {
  console.log(JSON.stringify({ level: 'info', msg: `Unified Decision API running on port ${PORT}` }));
});

export default app;
EOF

echo "✅ All files created."
echo ""
echo "Next steps:"
echo "  1. Edit .env — add your ANTHROPIC_API_KEY"
echo "  2. npm install"
echo "  3. npm run dev"
echo "  4. Test: POST /v1/decide"