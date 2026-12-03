import { CSIRT_BRAND } from '@/lib/csirt/brand'
import {
  escapeHtml,
  getEmailPublicBaseUrl,
  renderActionButtons,
  renderBrandRibbon,
  renderEmailFooter,
  renderEmailShell,
  renderInfoNotice,
  renderMetaTable,
} from '@/lib/csirt/email-template-utils'
import { buildUnsubscribeUrl } from '@/lib/admin/newsletter-unsubscribe'
import { sendEmailResult } from '@/lib/services/email'

/** Confirmation envoyée à la personne qui vient de s'abonner. */
export async function sendNewsletterSubscriptionConfirmation(input: {
  to: string
  fullName: string
  reference: string
  subscriberId: string
}): Promise<{ ok: boolean; error?: string }> {
  const name = input.fullName.trim()
  const greeting = name ? `Bonjour ${escapeHtml(name)},` : 'Bonjour,'
  const unsubscribeUrl = buildUnsubscribeUrl({ id: input.subscriberId, email: input.to })
  const alertsUrl = `${getEmailPublicBaseUrl()}/actualites`

  const body = `
    ${renderBrandRibbon({
      eyebrow: `Abonnement · ${CSIRT_BRAND.name}`,
      title: 'Votre inscription est confirmée',
      subtitle: 'Vous recevrez les alertes et publications officielles du CSIRT-ARPT.',
      dark: true,
    })}

    <tr>
      <td style="padding:24px 30px 8px;">
        <p style="margin:0 0 12px;font-size:15px;line-height:1.7;color:#0f172a;">
          ${greeting}
        </p>
        <p style="margin:0;font-size:15px;line-height:1.7;color:#334155;">
          Votre demande d’abonnement aux alertes ${escapeHtml(CSIRT_BRAND.name)} a bien été enregistrée.
          Conservez la référence ci-dessous.
        </p>
      </td>
    </tr>

    <tr>
      <td style="padding:16px 30px 0;">
        ${renderMetaTable([
          { label: 'Référence', value: input.reference },
          { label: 'Adresse', value: input.to },
        ])}
      </td>
    </tr>

    <tr>
      <td style="padding:18px 30px 0;">
        ${renderInfoNotice(
          'Ce message confirme uniquement votre inscription. Les alertes suivantes vous seront adressées à cette même adresse.',
          'neutral'
        )}
      </td>
    </tr>

    <tr>
      <td style="padding:22px 30px 8px;">
        ${renderActionButtons([
          { label: 'Voir les alertes', href: alertsUrl, primary: true },
          { label: 'Se désabonner', href: unsubscribeUrl },
        ])}
      </td>
    </tr>

    ${renderEmailFooter(
      `Message transmis par ${CSIRT_BRAND.name}. Pour toute question : ${CSIRT_BRAND.email}.`
    )}
  `

  const html = renderEmailShell({
    title: `Confirmation d’abonnement — ${CSIRT_BRAND.name}`,
    preheader: `Inscription enregistrée. Référence ${input.reference}.`,
    accentColor: '#0d5c3d',
    body,
  })

  const sent = await sendEmailResult({
    to: input.to,
    subject: `[${CSIRT_BRAND.name}] Confirmation d’abonnement ${input.reference}`,
    html,
  })
  return sent.ok ? { ok: true } : { ok: false, error: sent.error }
}
