//! HF Hub oficial: descarga de datasets/modelos.

use hf_hub::api::sync::ApiBuilder;
use hf_hub::{Repo, RepoType};

/// Descarga (o reutiliza la caché de) un archivo de un repo de HF.
///
/// - `tipo_repo`: `dataset` | `model` | `space`.
/// - `token`: opcional; para repos privados o con rate-limit.
///
/// Devuelve la ruta local del archivo ya descargado.
pub fn descargar_hf(
    repo_id: String,
    archivo: String,
    tipo_repo: String,
    token: Option<String>,
) -> Result<String, String> {
    let api = ApiBuilder::new()
        .with_token(token.filter(|t| !t.trim().is_empty()))
        .build()
        .map_err(|e| format!("HF hub: {e}"))?;

    let repo = match tipo_repo.as_str() {
        "dataset" => Repo::new(repo_id, RepoType::Dataset),
        "space" => Repo::new(repo_id, RepoType::Space),
        _ => Repo::new(repo_id, RepoType::Model),
    };

    let ruta = api
        .repo(repo)
        .get(&archivo)
        .map_err(|e| format!("HF descarga: {e}"))?;
    Ok(ruta.to_string_lossy().to_string())
}

/// Carpeta de caché que usa hf-hub (útil para mostrarla/limpiarla).
pub fn cache_hf() -> Result<String, String> {
    let api = ApiBuilder::new()
        .build()
        .map_err(|e| format!("HF hub: {e}"))?;
    Ok(api.cache_dir().to_string_lossy().to_string())
}
