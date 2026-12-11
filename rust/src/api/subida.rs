//! Subida de archivos a HF por la API de commits (HTTP, sin git).

use base64::Engine;
use serde_json::json;

/// Sube un archivo local a `repo_id` en la ruta `ruta_repo`.
///
/// Usa el endpoint de commits de HF con el contenido en base64: sirve
/// para archivos chicos/medianos. Para datasets enormes conviene el flujo
/// LFS por NDJSON (pendiente de portar).
pub fn subir_hf(
    repo_id: String,
    tipo_repo: String,
    ruta_local: String,
    ruta_repo: String,
    token: String,
    mensaje: String,
) -> Result<String, String> {
    if token.trim().is_empty() {
        return Err("falta el token de HF".to_string());
    }
    let bytes = std::fs::read(&ruta_local).map_err(|e| format!("leer {ruta_local}: {e}"))?;
    let contenido = base64::engine::general_purpose::STANDARD.encode(bytes);
    let base = match tipo_repo.as_str() {
        "dataset" => "https://huggingface.co/api/datasets",
        "space" => "https://huggingface.co/api/spaces",
        _ => "https://huggingface.co/api/models",
    };
    let url = format!("{base}/{repo_id}/commit/main");

    let cliente = reqwest::blocking::Client::builder()
        .build()
        .map_err(|e| format!("http: {e}"))?;
    let resp = cliente
        .post(&url)
        .bearer_auth(token.trim())
        .json(&json!({
            "summary": mensaje,
            "files": [{
                "path": ruta_repo,
                "content": contenido,
                "encoding": "base64",
            }],
        }))
        .send()
        .map_err(|e| format!("subir: {e}"))?;

    let estado = resp.status();
    let cuerpo = resp.text().unwrap_or_default();
    if !estado.is_success() {
        return Err(format!("HF respondió {estado}: {cuerpo}"));
    }
    Ok(cuerpo)
}
