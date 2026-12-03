import { ActionForm } from '../../components/ActionForm';
import { PageHeader } from '../../components/PageHeader';
import { api } from '../../lib/api';
import { fmtDate, t } from '../../lib/i18n';
import { saveEmailSettingsAction, savePaymentSettingsAction, savePushSettingsAction, saveSmsSettingsAction, sendTestEmailAction, sendTestPushAction, sendTestSmsAction } from '../actions';

export const dynamic = 'force-dynamic';

interface SmsView {
  provider: string;
  apiKey: string | null;
  apiSecretSet: boolean;
  apiSecretHint: string | null;
  senderId: string;
  enabled: boolean;
  testMode: boolean;
  waitlistSms: boolean;
  /** 0-3; missing on an older API means 2. */
  sharePlaceTexts?: number;
  /** 0-5000 for the whole platform; missing on an older API. */
  platformPlaceTextsDaily?: number;
  otpTemplate: string;
  canStoreSecrets: boolean;
  balance: { balance: number; currency: string } | null;
  balanceError: string | null;
}

interface SmsLogRow {
  id: string;
  to: string;
  purpose: string;
  status: string;
  error: string | null;
  testMode: boolean;
  providerMessageId: string | null;
  createdAt: string;
}

interface EmailView {
  host: string;
  port: number;
  secure: boolean;
  user: string;
  passSet: boolean;
  from: string;
  alertTo: string[];
  enabled: boolean;
  canStoreSecrets: boolean;
}

interface PushView {
  projectId: string;
  clientEmail: string;
  privateKeySet: boolean;
  enabled: boolean;
  canStoreSecrets: boolean;
  devices: number;
  myDevices: number;
}

interface PaymentView {
  provider: 'kbzpay' | 'wavepay';
  plain: Record<string, string>;
  secrets: Record<string, { set: boolean; hint: string | null }>;
  mode: 'sandbox' | 'production';
  enabled: boolean;
  canStoreSecrets: boolean;
  callbackUrl: string;
}

export default async function SettingsPage() {
  const [tr, sms, log, pays, push, mail] = await Promise.all([
    t(),
    api<SmsView>('/admin/settings/sms'),
    api<SmsLogRow[]>('/admin/sms-log?limit=20'),
    api<PaymentView[]>('/admin/settings/payments'),
    api<PushView>('/admin/settings/push'),
    api<EmailView>('/admin/settings/email'),
  ]);
  const label = (k: string) => (tr as unknown as Record<string, string>)[`f_${k}`] ?? k;
  const configured = !!sms.apiKey && sms.apiSecretSet && !!sms.senderId;
  const preview = sms.otpTemplate.replaceAll('{code}', '482913').replaceAll('{minutes}', '5');
  return (
    <>
      <PageHeader title={tr.settings} />
      <h2>{tr.smsTitle}</h2>
      <div className="card">
        <p className="muted">{tr.smsHint}</p>
        <p>
          {tr.status}:{' '}
          <span className={`badge ${sms.enabled && configured ? 'PUBLISHED' : 'SUBMITTED'}`}>
            {sms.enabled && configured ? tr.smsOn : configured ? tr.smsOff : tr.smsNotConfigured}
          </span>{' '}
          {sms.testMode && <span className="badge SUBMITTED">{tr.smsTestMode}</span>}
        </p>
        {configured && (
          <p>
            {tr.smsBalance}:{' '}
            {sms.balance ? <strong>{sms.balance.balance.toLocaleString()} {sms.balance.currency}</strong> : <span className="error-text">{sms.balanceError}</span>}
          </p>
        )}
        {!sms.canStoreSecrets && <div className="error">{tr.smsNoKey}</div>}
        <ActionForm action={saveSmsSettingsAction} submitLabel={tr.save} okText={{ saved: tr.saved }}>
          <div className="grid">
            <div className="field">
              <label>{tr.smsApiKey}</label>
              <input name="apiKey" autoComplete="off" placeholder={sms.apiKey ?? ''} />
              {sms.apiKey && <small className="muted">{tr.smsKeepHint}</small>}
            </div>
            <div className="field">
              <label>{tr.smsApiSecret}</label>
              <input name="apiSecret" type="password" autoComplete="new-password" placeholder={sms.apiSecretHint ?? ''} />
              {sms.apiSecretSet && <small className="muted">{tr.smsKeepHint}</small>}
            </div>
            <div className="field">
              <label>{tr.smsSender}</label>
              <input name="senderId" defaultValue={sms.senderId} maxLength={20} placeholder="SMSPoh" />
              <small className="muted">{tr.smsSenderHint}</small>
            </div>
          </div>
          <div className="field">
            <label>{tr.smsTemplate}</label>
            <input name="otpTemplate" defaultValue={sms.otpTemplate} maxLength={300} required />
            <small className="muted">{tr.smsTemplateHint} — {preview} ({preview.length} / 160)</small>
          </div>
          <label className="check"><input type="checkbox" name="enabled" defaultChecked={sms.enabled} /> {tr.smsEnabled}</label>
          <label className="check"><input type="checkbox" name="testMode" defaultChecked={sms.testMode} /> {tr.smsTestModeLabel}</label>
          <label className="check"><input type="checkbox" name="waitlistSms" defaultChecked={sms.waitlistSms !== false} /> {tr.smsWaitlistLabel}</label>
          {sms.sharePlaceTexts !== undefined && (
          <>
            <div className="field">
              <label htmlFor="sharePlaceTexts">{tr.shTextsPerPlace}</label>
              <select id="sharePlaceTexts" name="sharePlaceTexts" style={{ maxWidth: 120 }} defaultValue={String(sms.sharePlaceTexts)}>
                {[0, 1, 2, 3].map((n) => <option key={n} value={n}>{n}</option>)}
              </select>
              <small className="muted" style={{ display: "block" }}>{tr.shTextsPerPlaceHint}</small>
            </div>
            {sms.platformPlaceTextsDaily !== undefined && (
            <div className="field">
              <label htmlFor="platformPlaceTextsDaily">{tr.tcPlatformTextsDaily}</label>
              <input id="platformPlaceTextsDaily" name="platformPlaceTextsDaily" type="number" min={0} max={5000} step={1} style={{ maxWidth: 120 }} defaultValue={sms.platformPlaceTextsDaily} />
              <small className="muted" style={{ display: "block" }}>{tr.tcPlatformTextsDailyHint}</small>
            </div>
            )}
            <small className="muted" style={{ display: "block" }}>{tr.shTextLimits}</small>
          </>
          )}
        </ActionForm>
      </div>

      {configured && (
        <>
          <h2>{tr.smsTest}</h2>
          <div className="card">
            <ActionForm action={sendTestSmsAction} submitLabel={tr.smsSendTest} okText={{ testSent: tr.smsTestSent }}>
              <div className="field" style={{ maxWidth: 320 }}>
                <label>{tr.phone}</label>
                <input name="phone" inputMode="tel" placeholder="09xxxxxxxxx" required />
              </div>
            </ActionForm>
          </div>
        </>
      )}

      <h2>{tr.pushTitle}</h2>
      <div className="card" id="push">
        <p className="muted">{tr.pushHint}</p>
        <p>
          {tr.status}:{' '}
          <span className={`badge ${push.enabled && push.privateKeySet ? 'PUBLISHED' : 'SUBMITTED'}`}>
            {push.enabled && push.privateKeySet ? tr.providerOn : push.privateKeySet ? tr.providerOff : tr.providerNotConfigured}
          </span>{' '}
          · {tr.pushDevices}: <strong>{push.devices}</strong>
        </p>
        {push.privateKeySet && <p>{tr.pushKeySet}: <code>{push.projectId}</code> <span className="muted">({push.clientEmail})</span></p>}
        <ActionForm action={savePushSettingsAction} submitLabel={tr.save} okText={{ saved: tr.saved }}>
          <div className="field">
            <label>{tr.pushKey}</label>
            <input name="keyFile" type="file" accept="application/json,.json" />
            <small className="muted">{tr.pushKeyHint}{push.privateKeySet ? ` ${tr.keepSecretHint}.` : ''}</small>
          </div>
          <label className="check"><input type="checkbox" name="enabled" defaultChecked={push.enabled} /> {tr.pushEnabled}</label>
        </ActionForm>
        {push.privateKeySet && (
          <ActionForm action={sendTestPushAction} submitLabel={`${tr.pushTest} (${push.myDevices})`} variant="secondary" okText={{ pushTestSent: tr.pushTestSent }} />
        )}
      </div>

      <h2 id="email">{tr.emailTitle}</h2>
      <div className="card">
        <p className="muted">{tr.emailHint}</p>
        <p>
          <span className={`badge ${mail.enabled ? 'PUBLISHED' : 'SUBMITTED'}`}>{mail.enabled ? tr.providerOn : tr.providerOff}</span>
        </p>
        <ActionForm action={saveEmailSettingsAction} submitLabel={tr.save} okText={{ saved: tr.saved }}>
          <div className="grid">
            <div className="field">
              <label>{tr.emailHost}</label>
              <input name="host" defaultValue={mail.host} placeholder="smtp.example.com" autoComplete="off" />
            </div>
            <div className="field">
              <label>{tr.emailPort}</label>
              <input name="port" type="number" min={1} max={65535} defaultValue={mail.port} />
            </div>
            <div className="field">
              <label>{tr.emailUser}</label>
              <input name="user" defaultValue={mail.user} autoComplete="off" />
            </div>
            <div className="field">
              <label>{tr.emailPass}</label>
              <input name="pass" type="password" autoComplete="new-password" placeholder={mail.passSet ? '••••••••' : ''} />
              {mail.passSet && <small className="muted">{tr.keepSecretHint}</small>}
            </div>
            <div className="field">
              <label>{tr.emailFrom}</label>
              <input name="from" defaultValue={mail.from} placeholder="Event 360 <alerts@example.com>" />
            </div>
            <div className="field">
              <label>{tr.emailAlertTo}</label>
              <input name="alertTo" defaultValue={mail.alertTo.join(', ')} placeholder="ops@example.com, you@example.com" />
              <small className="muted">{tr.emailAlertToHint}</small>
            </div>
          </div>
          <label className="check"><input type="checkbox" name="secure" defaultChecked={mail.secure} /> {tr.emailSecure}</label>
          <label className="check"><input type="checkbox" name="enabled" defaultChecked={mail.enabled} /> {tr.emailEnabled}</label>
        </ActionForm>
        <div style={{ marginTop: 12 }}>
          <ActionForm action={sendTestEmailAction} submitLabel={tr.emailTest} variant="secondary" okText={{ emailTestSent: tr.emailTestSent }} />
        </div>
      </div>

      <h2>{tr.paymentsTitle}</h2>
      <p className="muted">{tr.paymentsHint}</p>
      {pays.map((p) => {
        const configured = Object.values(p.plain).every(Boolean) && Object.values(p.secrets).every((s) => s.set);
        return (
          <div className="card" key={p.provider} id={`pay-${p.provider}`}>
            <h3 className="card-title">
              {p.provider === 'kbzpay' ? 'KBZPay' : 'WavePay'}{' '}
              <span className={`badge ${p.enabled && configured ? 'PUBLISHED' : 'SUBMITTED'}`}>
                {p.enabled && configured ? tr.providerOn : configured ? tr.providerOff : tr.providerNotConfigured}
              </span>{' '}
              {p.mode === 'sandbox' && <span className="badge SUBMITTED">{tr.sandbox}</span>}
            </h3>
            <p className="muted">{p.provider === 'kbzpay' ? tr.kbzNote : tr.waveNote}</p>
            <p>{tr.callbackUrl}: <code>{p.callbackUrl}</code></p>
            <ActionForm action={savePaymentSettingsAction} submitLabel={tr.save} okText={{ saved: tr.saved }}>
              <input type="hidden" name="provider" value={p.provider} />
              <div className="grid">
                {Object.entries(p.plain).map(([k, v]) => (
                  <div className="field" key={k}>
                    <label>{label(k)}</label>
                    <input name={`v_${k}`} defaultValue={v} autoComplete="off" />
                  </div>
                ))}
                {Object.entries(p.secrets).map(([k, s]) => (
                  <div className="field" key={k}>
                    <label>{label(k)}</label>
                    <input name={`v_${k}`} type="password" autoComplete="new-password" placeholder={s.hint ?? ''} />
                    {s.set && <small className="muted">{tr.keepSecretHint}</small>}
                  </div>
                ))}
                <div className="field">
                  <label>{tr.mode}</label>
                  <select name="mode" defaultValue={p.mode}>
                    <option value="sandbox">{tr.sandbox}</option>
                    <option value="production">{tr.production}</option>
                  </select>
                </div>
              </div>
              <label className="check"><input type="checkbox" name="enabled" defaultChecked={p.enabled} /> {tr.enableProvider}</label>
            </ActionForm>
          </div>
        );
      })}

      <h2>{tr.smsLog}</h2>
      <div className="table-card">
        {log.length === 0 ? (
          <p className="muted">{tr.nothingYet}</p>
        ) : (
          <table>
            <thead><tr><th>{tr.time}</th><th>{tr.phone}</th><th>{tr.smsPurpose}</th><th>{tr.status}</th><th /></tr></thead>
            <tbody>
              {log.map((l) => (
                <tr key={l.id}>
                  <td>{fmtDate(l.createdAt, tr.lang)}</td>
                  <td>{l.to}</td>
                  <td>{l.purpose === 'otp' ? tr.smsPurposeOtp : tr.smsPurposeTest}{l.testMode ? ` · ${tr.smsTestMode}` : ''}</td>
                  <td><span className={`badge ${l.status === 'accepted' ? 'PUBLISHED' : 'REJECTED'}`}>{l.status === 'accepted' ? tr.smsAccepted : tr.smsFailed}</span></td>
                  <td className="muted">{l.error ?? ''}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </>
  );
}
