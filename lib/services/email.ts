import { getPlatformSettings } from '@/lib/services/platform-settings';
import {
  sendSmtpMail,
  smtpConfigReady,
  type SmtpMailAttachment,
} from '@/lib/services/smtp-mailer';
import { isMockDataEnabled } from '@/lib/mock/config';

type SendMailInput = {
  to: string;
  subject: string;
  html: string;
  cc?: string | string[];
  attachments?: SmtpMailAttachment[];
};

export type SendEmailResult = { ok: true } | { ok: false; error: string };

export async function sendEmailResult(input: SendMailInput): Promise<SendEmailResult> {
  const config = await getPlatformSettings();

  if (!smtpConfigReady(config)) {
    console.error(
      '[email] SMTP non configuré. Aucun message envoyé à',
      input.to,
      '— sujet :',
      input.subject
    );
    if (isMockDataEnabled() || process.env.NODE_ENV === 'development') {
      console.log('[email:mock]', input.to, input.cc ? `cc:${input.cc}` : '', input.subject);
    }
    return { ok: false, error: 'La messagerie du site n’est pas configurée.' };
  }

  const result = await sendSmtpMail(config, input);
  if (!result.ok) {
    console.error('[email] Échec d’envoi vers', input.to, '—', result.error);
    return { ok: false, error: result.error };
  }
  return { ok: true };
}

export async function sendEmail(input: SendMailInput): Promise<boolean> {
  const result = await sendEmailResult(input);
  return result.ok;
}
