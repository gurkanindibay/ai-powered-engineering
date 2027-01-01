//! Receipt PDF with a verification QR code, SPEC-007 R3.
//!
//! The PDF is rendered from the stored receipt (the issued document's snapshot);
//! nothing is recomputed. The QR code points to the public verification endpoint,
//! which confirms the receipt number, date, amount and issuer without disclosing
//! the payer (KVKK).

use chrono::{DateTime, Utc};
use printpdf::{
    Color, IndirectFontRef, Line, Mm, PdfDocument, PdfLayerReference, Point, Rect, Rgb,
};
use rust_decimal::Decimal;

pub use crate::money_format::format_try;

use crate::models::{PaymentChannel, PaymentReceipt, ReceiptVerification, LEDGER_KIND_REVERSAL};

const FONT_REGULAR: &[u8] = include_bytes!("../../assets/fonts/DejaVuSans.ttf");
const FONT_BOLD: &[u8] = include_bytes!("../../assets/fonts/DejaVuSans-Bold.ttf");

/// The public URL that verifies a receipt (encoded in the QR code).
pub fn verification_url(receipt: &PaymentReceipt) -> String {
    format!(
        "{}/api/v1/public/receipts/verify?no={}&h={}",
        crate::services::card_payment_service::public_base_url(),
        receipt.receipt_number,
        receipt.verification_hash
    )
}

fn role_tr(role: &str) -> &'static str {
    match role {
        "TENANT" => "Kiracı",
        _ => "Kat Maliki",
    }
}

fn channel_tr(channel: &str) -> &str {
    match channel {
        "VIRTUAL_IBAN" => "Sanal IBAN havale/EFT",
        "BANK_STATEMENT" => "Banka ekstresi",
        "BANK_TRANSFER" => "Havale/EFT",
        "CREDIT_CARD" => "Kredi kartı",
        "MANUAL_CASH" | "CASH" => "Nakit",
        "INTER_LEDGER" => "Avanstan virman",
        "ONLINE_PAYMENT" => "Çevrimiçi ödeme",
        other => other,
    }
}

fn expense_tr(expense: &str) -> &str {
    match expense {
        "OPERATIONAL_DUES" => "Aidat (işletme)",
        "CAPITAL_DUES" => "Demirbaş / yatırım",
        other => other,
    }
}

/// The site's local calendar date; receipts carry no meaningful time of day.
fn istanbul_date(ts: DateTime<Utc>) -> String {
    ts.with_timezone(&chrono_tz::Europe::Istanbul)
        .format("%d.%m.%Y")
        .to_string()
}

fn html_escape(text: &str) -> String {
    text.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

// The CSP hash must match these exact bytes. The security tests verify the policy.
const VERIFICATION_STYLE: &str = r#"
:root { color-scheme: light; font-family: system-ui, sans-serif; color: #172b40; background: #eef3f8; }
* { box-sizing: border-box; }
body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 1rem; }
main { width: min(100%, 36rem); background: #fff; border: 1px solid #cbd5e1; border-radius: 1rem; overflow: hidden; box-shadow: 0 0.5rem 2rem #172b4014; }
header { padding: 1.5rem; background: #f8fafc; border-bottom: 1px solid #cbd5e1; }
.brand { margin: 0 0 0.5rem; font-size: 0.875rem; font-weight: 700; color: #42566d; }
h1 { margin: 0; font-size: clamp(1.5rem, 5vw, 2rem); line-height: 1.2; }
.valid h1 { color: #14613d; }
.invalid h1, .reversed h1 { color: #943b13; }
section { padding: 1.5rem; }
dl { margin: 0; }
dt { color: #42566d; font-size: 0.875rem; font-weight: 600; }
dd { margin: 0.25rem 0 1rem; overflow-wrap: anywhere; }
dd:last-child { margin-bottom: 0; }
p { line-height: 1.5; }
"#;

pub const VERIFICATION_CSP: &str = "default-src 'none'; style-src 'sha256-ccBOA0A+5UvgJblYFM54GD9p+CCr4gG8bP1dqawLsxY='; frame-ancestors 'none'; base-uri 'none'";

/// What a third party sees after scanning a receipt's QR code. No payer data is disclosed.
pub fn verification_page(check: &ReceiptVerification) -> String {
    let (heading, status) = match (check.valid, check.reversed) {
        (false, _) => ("Makbuz doğrulanamadı", "invalid"),
        (true, true) => ("Makbuz iptal edilmiş", "reversed"),
        (true, false) => ("Makbuz geçerli", "valid"),
    };
    let mut rows = vec![("Makbuz no", check.receipt_number.clone())];
    if let Some(kind) = &check.receipt_type {
        let kind = match kind.as_str() {
            LEDGER_KIND_REVERSAL => "İptal makbuzu",
            _ => "Tahsilat makbuzu",
        };
        rows.push(("Tür", kind.to_string()));
    }
    if let Some(issued_at) = check.issued_at {
        rows.push(("Tarih", istanbul_date(issued_at)));
    }
    if let Some(amount) = check.total_amount {
        rows.push(("Tutar", format!("₺{}", format_try(amount))));
    }
    if let Some(issuer) = &check.issuer_name {
        rows.push(("Düzenleyen", issuer.clone()));
    }
    if check.valid {
        let cancelled = if check.reversed { "Evet" } else { "Hayır" };
        rows.push(("İptal edildi mi", cancelled.to_string()));
    }
    let list: String = rows
        .iter()
        .map(|(label, value)| format!("<dt>{label}</dt><dd>{}</dd>", html_escape(value)))
        .collect();
    let note = if check.valid {
        ""
    } else {
        "<p>Bu numara ve doğrulama koduyla kayıtlı bir makbuz bulunamadı.</p>"
    };
    format!(
        "<!DOCTYPE html><html lang=\"tr\"><head><meta charset=\"utf-8\">\
         <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\
         <title>{heading}</title><style>{VERIFICATION_STYLE}</style></head>\
         <body><main class=\"{status}\"><header><p class=\"brand\">SitePulse · Makbuz doğrulama</p>\
         <h1>{heading}</h1></header><section>{note}<dl>{list}</dl></section></main></body></html>"
    )
}

/// Greedy word wrap to at most `width` characters per line.
fn wrap(text: &str, width: usize) -> Vec<String> {
    let width = width.max(1);
    let mut lines = Vec::new();
    for paragraph in text.split('\n') {
        let mut line = String::new();
        for word in paragraph.split_whitespace() {
            if !line.is_empty() && line.chars().count() + 1 + word.chars().count() > width {
                lines.push(std::mem::take(&mut line));
            }
            if word.chars().count() > width {
                if !line.is_empty() {
                    lines.push(std::mem::take(&mut line));
                }
                let chars: Vec<char> = word.chars().collect();
                for chunk in chars.chunks(width) {
                    let s: String = chunk.iter().collect();
                    if chunk.len() == width {
                        lines.push(s);
                    } else {
                        line = s;
                    }
                }
                continue;
            }
            if !line.is_empty() {
                line.push(' ');
            }
            line.push_str(word);
        }
        lines.push(line);
    }
    lines
}

const DOC_ROW_LABEL_X: f32 = 18.0;
const DOC_ROW_VALUE_X: f32 = 122.0;
const DOC_ROW_LABEL_CHARS: usize = 50;
const DOC_ROW_VALUE_CHARS: usize = 34;

fn layout_document_row(label: &str, value: &str) -> (Vec<String>, Vec<String>) {
    (
        wrap(label, DOC_ROW_LABEL_CHARS),
        wrap(value, DOC_ROW_VALUE_CHARS),
    )
}

struct Pen<'a> {
    layer: PdfLayerReference,
    regular: &'a IndirectFontRef,
    bold: &'a IndirectFontRef,
    y: f32,
}

impl Pen<'_> {
    fn text(&self, s: &str, size: f32, x: f32, bold: bool) {
        self.layer.use_text(
            s,
            size,
            Mm(x),
            Mm(self.y),
            if bold { self.bold } else { self.regular },
        );
    }
    fn row(&mut self, label: &str, value: &str) {
        self.text(label, 9.0, 18.0, false);
        self.text(value, 9.0, 70.0, true);
        self.y -= 5.5;
    }
    fn doc_row_lines(&mut self, label_lines: &[String], value_lines: &[String]) {
        let count = label_lines.len().max(value_lines.len()).max(1);
        for idx in 0..count {
            if let Some(l) = label_lines.get(idx) {
                self.text(l, 9.0, DOC_ROW_LABEL_X, false);
            }
            if let Some(v) = value_lines.get(idx) {
                self.text(v, 9.0, DOC_ROW_VALUE_X, true);
            }
            self.y -= 4.6;
        }
        self.y -= 0.9;
    }
    fn rule(&mut self) {
        self.layer.add_line(Line {
            points: vec![
                (Point::new(Mm(18.0), Mm(self.y)), false),
                (Point::new(Mm(192.0), Mm(self.y)), false),
            ],
            is_closed: false,
        });
        self.y -= 6.0;
    }
}

/// Renders one receipt as an A4 PDF. `unit_label` is the unit's display label.
pub fn render_receipt_pdf(
    receipt: &PaymentReceipt,
    unit_label: &str,
    cancelled: bool,
) -> Result<Vec<u8>, DocumentError> {
    let err = |e: &dyn std::fmt::Display| DocumentError(e.to_string());
    let reversal = receipt.receipt_type == LEDGER_KIND_REVERSAL;
    let title = if reversal {
        "İPTAL / İADE MAKBUZU"
    } else if cancelled {
        "TAHSİLAT MAKBUZU - İPTAL EDİLDİ"
    } else if receipt.payment_channel == PaymentChannel::InterLedger {
        "AVANS MAHSUP BELGESİ"
    } else {
        "TAHSİLAT MAKBUZU"
    };
    let (doc, page, layer) = PdfDocument::new(
        format!("{} {}", title, receipt.receipt_number),
        Mm(210.0),
        Mm(297.0),
        "receipt",
    );
    let regular = doc
        .add_external_font(std::io::Cursor::new(FONT_REGULAR))
        .map_err(|e| err(&e))?;
    let bold = doc
        .add_external_font(std::io::Cursor::new(FONT_BOLD))
        .map_err(|e| err(&e))?;
    let mut pen = Pen {
        layer: doc.get_page(page).get_layer(layer),
        regular: &regular,
        bold: &bold,
        y: 277.0,
    };

    // Issuer
    pen.text(
        receipt.issuer_name.as_deref().unwrap_or("Site Yönetimi"),
        13.0,
        18.0,
        true,
    );
    pen.y -= 6.0;
    if let Some(ref address) = receipt.issuer_address {
        for l in wrap(address, 90) {
            pen.text(&l, 8.5, 18.0, false);
            pen.y -= 4.5;
        }
    }
    let tax = match (&receipt.issuer_tax_id, &receipt.issuer_tax_office) {
        (Some(id), Some(office)) => Some(format!("VKN/TCKN {} · {} V.D.", id, office)),
        (Some(id), None) => Some(format!("VKN/TCKN {}", id)),
        _ => None,
    };
    if let Some(t) = tax {
        pen.text(&t, 8.5, 18.0, false);
        pen.y -= 4.5;
    }
    pen.y -= 4.0;
    pen.text(title, 16.0, 18.0, true);
    pen.y -= 9.0;
    pen.rule();

    pen.row("Makbuz No", &receipt.receipt_number);
    pen.row("Düzenlenme", &istanbul_date(receipt.issued_at));
    if let Some(value_date) = receipt.value_date {
        pen.row("Valör tarihi", &value_date.format("%d.%m.%Y").to_string());
    }
    pen.row("Bağımsız bölüm", unit_label);
    let payer = match receipt.payer_relation() {
        Some(role) => format!("{} ({})", receipt.payer_name, role_tr(role.as_str())),
        None => receipt.payer_name.clone(),
    };
    let payer_label = if receipt.payment_channel == PaymentChannel::InterLedger {
        "Avans sahibi"
    } else {
        "Ödeyen"
    };
    pen.row(payer_label, &payer);
    if let Some(ref on_behalf) = receipt.on_behalf_of_name {
        pen.row(
            "Adına ödenen",
            &format!(
                "{} ({})",
                on_behalf,
                role_tr(
                    receipt
                        .on_behalf_of_role
                        .unwrap_or(receipt.payer_role)
                        .as_str()
                )
            ),
        );
    }
    pen.row("Ödeme kanalı", channel_tr(receipt.payment_channel.as_str()));
    if let Some(ref reference) = receipt.channel_reference {
        pen.row(
            if reversal {
                "İptal edilen makbuz"
            } else {
                "Kanal referansı"
            },
            reference,
        );
    }
    pen.y -= 2.0;
    pen.text("Tutar", 10.0, 18.0, false);
    pen.text(
        &format!("₺{}", format_try(receipt.total_amount)),
        16.0,
        70.0,
        true,
    );
    pen.y -= 9.0;
    pen.rule();

    // Allocation
    pen.text("Mahsup edilen borçlar", 10.0, 18.0, true);
    pen.y -= 6.0;
    pen.text("Dönem", 8.5, 18.0, true);
    pen.text("Borç türü", 8.5, 75.0, true);
    pen.text("Anapara", 8.5, 128.0, true);
    pen.text("Gecikme tazminatı", 8.5, 155.0, true);
    pen.y -= 5.0;
    if receipt.allocation_breakdown.is_empty() {
        pen.text("—", 9.0, 18.0, false);
        pen.y -= 5.0;
    }
    for item in &receipt.allocation_breakdown {
        if pen.y < 70.0 {
            break;
        }
        pen.text(&item.period, 9.0, 18.0, false);
        pen.text(expense_tr(item.expense_type.as_str()), 9.0, 75.0, false);
        pen.text(&format_try(item.principal_paid), 9.0, 128.0, false);
        pen.text(&format_try(item.penalty_paid), 9.0, 155.0, false);
        pen.y -= 5.0;
    }
    pen.y -= 2.0;
    pen.row(
        "Toplam anapara",
        &format!("₺{}", format_try(receipt.allocated_principal)),
    );
    pen.row(
        "Toplam gecikme tazminatı",
        &format!("₺{}", format_try(receipt.allocated_penalty)),
    );
    if receipt.allocated_advance > Decimal::ZERO {
        let whose = receipt
            .advance_debtor_type
            .as_deref()
            .map(role_tr)
            .unwrap_or("Ödeyen");
        pen.row(
            "Avans (fazla ödeme)",
            &format!(
                "₺{} · {} avansı",
                format_try(receipt.allocated_advance),
                whose
            ),
        );
    }
    pen.rule();

    if let Some(ref note) = receipt.legal_statutory_note {
        for l in wrap(note, 105).into_iter().take(10) {
            pen.text(&l, 8.0, 18.0, false);
            pen.y -= 4.2;
        }
        pen.y -= 3.0;
    }

    // Verification
    let url = verification_url(receipt);
    let qr = qrcode::QrCode::new(url.as_bytes()).map_err(|e| DocumentError(e.to_string()))?;
    let modules = qr.width();
    let size_mm = 32.0_f32;
    let cell = size_mm / modules as f32;
    let (left, top) = (18.0_f32, 52.0_f32);
    pen.layer
        .set_fill_color(Color::Rgb(Rgb::new(0.0, 0.0, 0.0, None)));
    for (i, color) in qr.to_colors().iter().enumerate() {
        if *color == qrcode::Color::Dark {
            let (x, y) = ((i % modules) as f32, (i / modules) as f32);
            let x0 = left + x * cell;
            let y0 = top - (y + 1.0) * cell;
            pen.layer
                .add_rect(Rect::new(Mm(x0), Mm(y0), Mm(x0 + cell), Mm(y0 + cell)));
        }
    }
    pen.y = 48.0;
    pen.text("Doğrulama", 9.0, 56.0, true);
    pen.y -= 5.0;
    pen.text(
        "Makbuzu doğrulamak için QR kodu okutun veya adresi açın:",
        8.0,
        56.0,
        false,
    );
    pen.y -= 4.5;
    // A URL has no spaces to wrap at: cut it into fixed-width pieces.
    let url_chars: Vec<char> = url.chars().collect();
    for l in url_chars.chunks(78).map(|c| c.iter().collect::<String>()) {
        pen.text(&l, 7.0, 56.0, false);
        pen.y -= 4.0;
    }
    pen.y -= 1.0;
    pen.text(
        &format!("Doğrulama kodu: {}", receipt.verification_hash),
        7.0,
        56.0,
        false,
    );
    pen.y = 12.0;
    pen.text(
        "Bu makbuz SitePulse tarafından elektronik olarak düzenlenmiştir.",
        7.5,
        18.0,
        false,
    );

    doc.save_to_bytes()
        .map_err(|e| DocumentError(e.to_string()))
}

// ---------------------------------------------------------------------------
// SPEC-009: generic text documents (ihtarname draft, rent-deduction
// certificate, account report, evidence pack). Coordinates are layout values,
// not money; every amount arrives already formatted.
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[error("The document could not be rendered: {0}")]
pub struct DocumentError(pub String);

/// A table: header cells and rows of the same width.
#[derive(Debug, Clone, Default)]
pub struct DocTable {
    pub headers: Vec<String>,
    pub rows: Vec<Vec<String>>,
}

#[derive(Debug, Clone, Default)]
pub struct DocSection {
    pub heading: Option<String>,
    /// Label / value pairs.
    pub rows: Vec<(String, String)>,
    pub paragraphs: Vec<String>,
    pub table: Option<DocTable>,
}

#[derive(Debug, Clone, Default)]
pub struct TextDocument {
    pub issuer: String,
    pub issuer_lines: Vec<String>,
    pub title: String,
    pub sections: Vec<DocSection>,
    pub footer: String,
}

/// `format_try` with the lira sign, for document rows.
pub fn try_amount(amount: Decimal) -> String {
    let text = format_try(amount);
    match text.strip_prefix('-') {
        Some(absolute) => format!("-₺{absolute}"),
        None => format!("₺{text}"),
    }
}

/// Renders a multi-page A4 document with the embedded DejaVu fonts.
pub fn render_text_document(document: &TextDocument) -> Result<Vec<u8>, DocumentError> {
    let err = |e: &dyn std::fmt::Display| DocumentError(e.to_string());
    let (doc, page, layer) =
        PdfDocument::new(document.title.clone(), Mm(210.0), Mm(297.0), "page-1");
    let regular = doc
        .add_external_font(std::io::Cursor::new(FONT_REGULAR))
        .map_err(|e| err(&e))?;
    let bold = doc
        .add_external_font(std::io::Cursor::new(FONT_BOLD))
        .map_err(|e| err(&e))?;
    let mut pen = Pen {
        layer: doc.get_page(page).get_layer(layer),
        regular: &regular,
        bold: &bold,
        y: 277.0,
    };
    let mut pages = 1;
    let mut ensure = |pen: &mut Pen, needed: f32| {
        if pen.y - needed < 18.0 {
            pages += 1;
            let (p, l) = doc.add_page(Mm(210.0), Mm(297.0), format!("page-{}", pages));
            pen.layer = doc.get_page(p).get_layer(l);
            pen.y = 277.0;
        }
    };
    pen.text(&document.issuer, 13.0, 18.0, true);
    pen.y -= 6.0;
    for l in &document.issuer_lines {
        for w in wrap(l, 95) {
            pen.text(&w, 8.5, 18.0, false);
            pen.y -= 4.5;
        }
    }
    pen.y -= 4.0;
    for w in wrap(&document.title, 60) {
        pen.text(&w, 15.0, 18.0, true);
        pen.y -= 8.0;
    }
    pen.rule();
    for section in &document.sections {
        if let Some(ref h) = section.heading {
            ensure(&mut pen, 14.0);
            pen.text(h, 10.5, 18.0, true);
            pen.y -= 6.5;
        }
        for (label, value) in &section.rows {
            let (label_lines, value_lines) = layout_document_row(label, value);
            let line_count = label_lines.len().max(value_lines.len()).max(1);
            ensure(&mut pen, 4.6 * line_count as f32 + 1.5);
            pen.doc_row_lines(&label_lines, &value_lines);
        }
        for p in &section.paragraphs {
            for w in wrap(p, 105) {
                ensure(&mut pen, 5.0);
                pen.text(&w, 8.5, 18.0, false);
                pen.y -= 4.4;
            }
            pen.y -= 2.0;
        }
        if let Some(ref table) = section.table {
            let columns = table.headers.len().max(1);
            let width = 174.0 / columns as f32;
            let chars = ((width / 1.8) as usize).max(4);
            let cell = |s: &str| s.chars().take(chars).collect::<String>();
            ensure(&mut pen, 10.0);
            for (i, h) in table.headers.iter().enumerate() {
                pen.text(&cell(h), 8.0, 18.0 + width * i as f32, true);
            }
            pen.y -= 5.0;
            for row in &table.rows {
                // The first column names the row, so it wraps instead of being cut.
                let name = row.first().map(|c| wrap(c, chars)).unwrap_or_default();
                ensure(&mut pen, 5.0 * name.len().max(1) as f32);
                for (i, c) in row.iter().enumerate().take(columns).skip(1) {
                    pen.text(&cell(c), 8.0, 18.0 + width * i as f32, false);
                }
                for line in &name {
                    pen.text(&cell(line), 8.0, 18.0, false);
                    pen.y -= 4.6;
                }
            }
            pen.y -= 2.0;
        }
        pen.y -= 2.0;
        ensure(&mut pen, 8.0);
        pen.rule();
    }
    ensure(&mut pen, 10.0);
    for w in wrap(&document.footer, 110) {
        pen.text(&w, 7.5, 18.0, false);
        pen.y -= 4.0;
    }
    doc.save_to_bytes().map_err(|e| err(&e))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn verification_style_is_pinned_to_the_csp() {
        use base64::Engine;
        use sha2::{Digest, Sha256};

        let digest =
            base64::engine::general_purpose::STANDARD.encode(Sha256::digest(VERIFICATION_STYLE));
        assert_eq!(
            VERIFICATION_CSP,
            format!("default-src 'none'; style-src 'sha256-{digest}'; frame-ancestors 'none'; base-uri 'none'")
        );
    }

    #[test]
    fn verification_page_escapes_values_and_preserves_status_details() {
        let mut check = ReceiptVerification {
            valid: true,
            receipt_number: "<script>bad</script>".to_string(),
            receipt_type: None,
            issued_at: None,
            total_amount: Some(Decimal::new(12345, 2)),
            issuer_name: Some("A & B \"Site\"".to_string()),
            reversed: false,
        };
        let page = verification_page(&check);
        assert!(page.contains("class=\"valid\""));
        assert!(page.contains("&lt;script&gt;bad&lt;/script&gt;"));
        assert!(page.contains("A &amp; B &quot;Site&quot;"));
        assert!(page.contains("₺123,45"));
        assert!(!page.contains("<script>"));

        check.reversed = true;
        let page = verification_page(&check);
        assert!(page.contains("class=\"reversed\""));
        assert!(page.contains("Makbuz iptal edilmiş"));

        check.valid = false;
        let page = verification_page(&check);
        assert!(page.contains("class=\"invalid\""));
        assert!(page.contains("&lt;script&gt;bad&lt;/script&gt;"));
        assert!(page.contains("A &amp; B &quot;Site&quot;"));
        assert!(page.contains("123,45"));
        assert!(!page.contains("İptal edildi mi"));
    }

    #[test]
    fn long_642_income_label_fits_in_label_column_without_crossing_value_column() {
        let label = "Gelir · 642 Gecikme tazminatı gelirleri (KMK m.20)";
        let value = "₺1.150,00";
        let (label_lines, value_lines) = layout_document_row(label, value);
        assert_eq!(label_lines, vec![label]);
        assert_eq!(value_lines, vec![value]);
        assert!(label_lines[0].chars().count() <= DOC_ROW_LABEL_CHARS);
        // Average 9pt DejaVuSans advance (~1.85mm) leaves a clear gap before DOC_ROW_VALUE_X (122mm).
        const { assert!(DOC_ROW_VALUE_X - DOC_ROW_LABEL_X >= 100.0) };
    }

    #[test]
    fn overlong_document_row_label_wraps_instead_of_overlapping_value() {
        let label =
            "Gider · 770 Çok uzun isimli genel yönetim ve dış cephe bakım onarım gider kalemi";
        let value = "₺12.345,67";
        let (label_lines, value_lines) = layout_document_row(label, value);
        assert!(label_lines.len() >= 2);
        assert!(label_lines
            .iter()
            .all(|line| line.chars().count() <= DOC_ROW_LABEL_CHARS));
        assert_eq!(value_lines, vec![value]);

        let doc = TextDocument {
            issuer: "Site".to_string(),
            title: "Test".to_string(),
            sections: vec![DocSection {
                heading: Some("1. Gelir ve gider raporu".to_string()),
                rows: vec![
                    (
                        "Gelir · 642 Gecikme tazminatı gelirleri (KMK m.20)".to_string(),
                        "₺1.150,00".to_string(),
                    ),
                    (label.to_string(), value.to_string()),
                ],
                ..DocSection::default()
            }],
            footer: "Footer".to_string(),
            ..TextDocument::default()
        };
        let bytes = render_text_document(&doc).expect("renders PDF");
        assert!(bytes.starts_with(b"%PDF-"));
    }
}
