//! HF Hub oficial: descarga de datasets/modelos.

use hf_hub::HFClientBuilder;

/// "autor/nombre" -> (autor, nombre). Sin "/" queda ("", repo_id).
fn split_repo(repo_id: &str) -> (String, String) {
    let partes: Vec<&str> = repo_id.split('/').collect();
    if partes.len() == 2 {
        (partes[0].to_string(), partes[1].to_string())
    } else {
        (String::new(), repo_id.to_string())
    }
}

fn cliente(token: Option<String>) -> Result<hf_hub::HFClientSync, String> {
    let mut b = HFClientBuilder::new();
    if let Some(t) = token.filter(|t| !t.trim().is_empty()) {
        b = b.token(t);
    }
    b.build_sync().map_err(|e| format!("HF hub: {e:?}"))
}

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
    let api = cliente(token)?;
    let (namespace, nombre) = split_repo(&repo_id);

    let ruta = match tipo_repo.to_lowercase().as_str() {
        "dataset" => api
            .dataset(&namespace, &nombre)
            .download_file()
            .filename(archivo)
            .send(),
        "space" => api
            .space(&namespace, &nombre)
            .download_file()
            .filename(archivo)
            .send(),
        _ => api
            .model(&namespace, &nombre)
            .download_file()
            .filename(archivo)
            .send(),
    }
    .map_err(|e| format!("HF descarga ({repo_id}): {e:?}"))?;
    Ok(ruta.to_string_lossy().to_string())
}

/// Carpeta de caché que usa HF (útil para mostrarla/limpiarla).
///
/// Sigue la convención de Hugging Face: HF_HUB_CACHE, o HF_HOME/hub, o el
/// cache del sistema en `huggingface/hub`.
pub fn cache_hf() -> Result<String, String> {
    for var in ["HF_HUB_CACHE", "HF_HOME"] {
        if let Ok(v) = std::env::var(var) {
            let v = v.trim();
            if !v.is_empty() {
                let base = v.trim_end_matches(['/', '\\']);
                return Ok(if var == "HF_HOME" {
                    format!("{base}/hub")
                } else {
                    base.to_string()
                });
            }
        }
    }
    let base = std::env::var("LOCALAPPDATA")
        .or_else(|_| std::env::var("XDG_CACHE_HOME"))
        .or_else(|_| std::env::var("HOME"))
        .map_err(|_| "cache_hf: no hay carpeta de caché".to_string())?;
    Ok(format!("{base}/huggingface/hub"))
}
