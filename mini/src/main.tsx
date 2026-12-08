import { TDSMobileAITProvider } from '@toss/tds-mobile-ait';
import React from 'react';
import { createRoot } from 'react-dom/client';
import { HashRouter, Navigate, Route, Routes } from 'react-router-dom';
import { Draft } from './routes/Draft';
import { Ledger } from './routes/Ledger';
import { TripDetail } from './routes/TripDetail';
import { Trips } from './routes/Trips';
import './styles.css';

// 화면은 전부 이 번들 안에서 그린다(자사 사이트·iframe 없음). 첫 화면에서 아무 창도 자동으로 띄우지 않는다.
createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <TDSMobileAITProvider>
      <HashRouter>
        <Routes>
          <Route path="/trips" element={<Trips />} />
          <Route path="/trips/new" element={<Draft />} />
          <Route path="/trips/:tripId" element={<TripDetail />} />
          <Route path="/trips/:tripId/ledger" element={<Ledger />} />
          <Route path="*" element={<Navigate to="/trips" replace />} />
        </Routes>
      </HashRouter>
    </TDSMobileAITProvider>
  </React.StrictMode>,
);
