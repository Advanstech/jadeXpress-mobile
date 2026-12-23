import { createServer } from 'node:http';

const PORT = Number(process.env.PORT ?? 4010);
const STORE_ID = '11111111-1111-4111-8111-111111111111';
const STAFF = {
  id: '22222222-2222-4222-8222-222222222222',
  firstName: 'Ama',
  lastName: 'Mensah',
  role: 'manager',
  storeId: STORE_ID,
  avatarUrl: null,
};

const branch = {
  id: STORE_ID,
  code: 'DZW',
  name: 'Dzorwulu Branch',
  city: 'Accra',
  status: 'active',
};

const kpis = {
  today: { revenuePesewas: 842650, saleCount: 27 },
  inventory: {
    stockHealthIndex: 92,
    lowStockProducts: 6,
    totalProducts: 684,
  },
  finance: { accountsPayablePesewas: 1284000, overduePayablesCount: 2 },
};

const sparkline = [
  { date: '2026-11-15', revenue: 612400, count: 19 },
  { date: '2026-11-16', revenue: 588200, count: 17 },
  { date: '2026-11-17', revenue: 713800, count: 23 },
  { date: '2026-11-18', revenue: 695100, count: 21 },
  { date: '2026-11-19', revenue: 804600, count: 25 },
  { date: '2026-11-20', revenue: 742900, count: 24 },
  { date: '2026-11-21', revenue: 918300, count: 31 },
  { date: '2026-11-22', revenue: 866500, count: 29 },
  { date: '2026-11-23', revenue: 758200, count: 23 },
  { date: '2026-11-24', revenue: 803900, count: 26 },
  { date: '2026-11-25', revenue: 889700, count: 28 },
  { date: '2026-11-26', revenue: 936400, count: 30 },
  { date: '2026-11-27', revenue: 871200, count: 27 },
  { date: '2026-11-28', revenue: 842650, count: 27 },
];

const liveFeed = [
  {
    type: 'sale',
    severity: 'info',
    text: 'Card sale completed at the Dzorwulu till',
    amountPesewas: 18600,
  },
  {
    type: 'stock_alert',
    severity: 'warning',
    text: 'Vitamin C 1000mg is below its reorder level',
  },
  {
    type: 'sale',
    severity: 'info',
    text: 'MoMo collection confirmed for online order JX-4821',
    amountPesewas: 32400,
  },
  {
    type: 'stock_in',
    severity: 'info',
    text: 'Purchase order PO-2026-117 received into stock',
  },
  {
    type: 'refund',
    severity: 'warning',
    text: 'Refund requested for a damaged personal-care item',
    amountPesewas: 12900,
  },
];

const approvals = {
  eod: [
    {
      id: 'eod-1',
      businessDate: '2026-11-27',
      systemTotal: 871200,
      status: 'pending_approval',
      createdAt: '2026-11-27T19:14:00.000Z',
    },
  ],
  refunds: [
    {
      id: 'refund-1',
      reason: 'damaged_item',
      notes: 'Sealed product returned by customer',
      totalAmountPesewas: 12900,
      status: 'pending',
      createdAt: '2026-11-28T09:42:00.000Z',
    },
  ],
  expenses: [
    {
      id: 'expense-1',
      description: 'Cold-chain courier',
      categoryName: 'Logistics',
      vendor: 'SwiftMove',
      amountPesewas: 18500,
      approvedById: null,
      createdAt: '2026-11-28T08:20:00.000Z',
    },
  ],
  purchaseOrders: [
    {
      id: 'po-1',
      poNumber: 'PO-2026-118',
      storeName: 'Dzorwulu Branch',
      paymentStatus: 'unpaid',
      totalPesewas: 642000,
      status: 'pending_approval',
      createdAt: '2026-11-27T16:05:00.000Z',
    },
  ],
  authorizations: [
    {
      id: 'pay-1',
      title: 'Supplier settlement',
      payeeName: 'PharmaSource Ltd',
      paymentMethod: 'bank transfer',
      amountPesewas: 380000,
      status: 'pending',
      createdAt: '2026-11-27T13:30:00.000Z',
    },
  ],
  transfers: [
    {
      id: 'transfer-1',
      transferNumber: 'TR-2026-044',
      fromStoreName: 'Dzorwulu Branch',
      toStoreName: 'Israel Park',
      totalUnits: 24,
      totalCostPesewas: 156000,
      status: 'pending_approval',
      createdAt: '2026-11-27T11:10:00.000Z',
    },
  ],
};

const sales = [
  {
    receiptNumber: 'DZW-4829',
    totalPesewas: 18600,
    status: 'completed',
    tenderType: 'card',
    createdAt: '2026-11-28T10:42:00.000Z',
    cashier: { firstName: 'Kofi', lastName: 'Boateng' },
    items: [{ productNameSnapshot: 'Vitamin C 1000mg', quantity: 2 }],
  },
  {
    receiptNumber: 'DZW-4828',
    totalPesewas: 32400,
    status: 'completed',
    tenderType: 'momo',
    createdAt: '2026-11-28T10:18:00.000Z',
    cashier: { firstName: 'Kofi', lastName: 'Boateng' },
    items: [{ productNameSnapshot: 'Omega-3 Fish Oil', quantity: 1 }],
  },
  {
    receiptNumber: 'DZW-4827',
    totalPesewas: 9800,
    status: 'completed',
    tenderType: 'cash',
    createdAt: '2026-11-28T09:55:00.000Z',
    cashier: { firstName: 'Kofi', lastName: 'Boateng' },
    items: [{ productNameSnapshot: 'Paracetamol 500mg ×20', quantity: 1 }],
  },
  {
    receiptNumber: 'DZW-4826',
    totalPesewas: 45800,
    status: 'completed',
    tenderType: 'split',
    createdAt: '2026-11-28T09:31:00.000Z',
    cashier: { firstName: 'Kofi', lastName: 'Boateng' },
    items: [{ productNameSnapshot: 'Prenatal Multivitamin', quantity: 2 }],
  },
];

function envelope(data) {
  return JSON.stringify({
    success: true,
    data,
    timestamp: new Date().toISOString(),
  });
}

function send(res, status, payload) {
  res.writeHead(status, {
    'Content-Type': 'application/json',
    'Cache-Control': 'no-store',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'Authorization, Content-Type, X-Store-Id',
    'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
  });
  res.end(payload);
}

const server = createServer((req, res) => {
  const url = new URL(req.url ?? '/', `http://${req.headers.host}`);
  const path = url.pathname.replace(/^\/api\/v1\/?/, '').replace(/\/$/, '');

  if (req.method === 'OPTIONS') {
    send(res, 204, '');
    return;
  }

  if (req.method === 'POST' && path === 'auth/login') {
    let body = '';
    req.on('data', (chunk) => {
      body += chunk;
    });
    req.on('end', () => {
      send(
        res,
        200,
        envelope({
          accessToken: 'preview-access-token',
          refreshToken: 'preview-refresh-token',
          staff: STAFF,
        }),
      );
    });
    return;
  }

  if (req.method === 'POST' && path === 'auth/logout') {
    send(res, 200, envelope({ ok: true }));
    return;
  }

  if (req.method === 'GET' && path === 'branches') {
    send(res, 200, envelope([branch]));
    return;
  }

  if (req.method === 'GET' && path === 'dashboard/kpis') {
    send(res, 200, envelope(kpis));
    return;
  }

  if (req.method === 'GET' && path === 'dashboard/sparkline') {
    send(res, 200, envelope(sparkline));
    return;
  }

  if (req.method === 'GET' && path === 'dashboard/live-feed') {
    send(res, 200, envelope(liveFeed));
    return;
  }

  if (req.method === 'GET' && path === 'eod') {
    send(res, 200, envelope(approvals.eod));
    return;
  }

  if (req.method === 'GET' && path === 'refunds') {
    send(res, 200, envelope(approvals.refunds));
    return;
  }

  if (req.method === 'GET' && path === 'expenses') {
    send(res, 200, envelope(approvals.expenses));
    return;
  }

  if (req.method === 'GET' && path === 'suppliers/purchase-orders/store') {
    send(res, 200, envelope(approvals.purchaseOrders));
    return;
  }

  if (req.method === 'GET' && path === 'payment-authorizations') {
    send(res, 200, envelope(approvals.authorizations));
    return;
  }

  if (req.method === 'GET' && path === 'inventory/transfers') {
    send(res, 200, envelope(approvals.transfers));
    return;
  }

  if (req.method === 'GET' && path === 'sales') {
    send(
      res,
      200,
      envelope({
        data: sales,
        meta: { page: 1, totalPages: 1, total: sales.length },
      }),
    );
    return;
  }

  if (req.method === 'GET') {
    send(res, 200, envelope([]));
    return;
  }

  send(res, 200, envelope({ ok: true }));
});

server.listen(PORT, '0.0.0.0', () => {
  console.log(`JadeXpress screenshot mock API on http://localhost:${PORT}/api/v1`);
});