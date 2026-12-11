//! Dataset: I/O JSONL, filtrado de contaminación, estadísticas y
//! generación combinatoria de historias.
//!
//! Las filas viajan como strings JSON (una por línea) para que la API
//! sea simple y estable a través de flutter_rust_bridge.

use std::collections::HashSet;
use std::fs::File;
use std::io::{BufRead, BufReader, BufWriter, Write};

use serde_json::Value;

/// Lee un JSONL y devuelve cada línea (no vacía) tal cual.
pub fn leer_jsonl(ruta: String) -> Result<Vec<String>, String> {
    let f = File::open(&ruta).map_err(|e| format!("abrir {ruta}: {e}"))?;
    let mut out = Vec::new();
    for (i, linea) in BufReader::new(f).lines().enumerate() {
        let linea = linea.map_err(|e| format!("leer línea {}: {e}", i + 1))?;
        if !linea.trim().is_empty() {
            out.push(linea);
        }
    }
    Ok(out)
}

/// Escribe un JSONL completo (crea carpetas si hace falta).
pub fn escribir_jsonl(ruta: String, lineas: Vec<String>) -> Result<usize, String> {
    if let Some(dir) = std::path::Path::new(&ruta).parent() {
        std::fs::create_dir_all(dir).map_err(|e| format!("crear {dir:?}: {e}"))?;
    }
    let f = File::create(&ruta).map_err(|e| format!("crear {ruta}: {e}"))?;
    let mut w = BufWriter::new(f);
    let mut n = 0;
    for linea in lineas {
        if linea.trim().is_empty() {
            continue;
        }
        writeln!(w, "{linea}").map_err(|e| format!("escribir: {e}"))?;
        n += 1;
    }
    w.flush().map_err(|e| format!("flush: {e}"))?;
    Ok(n)
}

/// Texto de una fila JSON: `campo` o, si falta, "text"/"content"/"prompt".
fn texto_de(v: &Value, campo: &str) -> String {
    let cand = [campo, "text", "content", "prompt", "instruction", "output"];
    for c in cand {
        if let Some(s) = v.get(c).and_then(|x| x.as_str()) {
            return s.to_string();
        }
    }
    v.to_string()
}

fn palabras(texto: &str) -> Vec<String> {
    texto
        .to_lowercase()
        .chars()
        .map(|c| if c.is_alphanumeric() { c } else { ' ' })
        .collect::<String>()
        .split_whitespace()
        .map(|s| s.to_string())
        .collect()
}

fn ngramas(texto: &str, n: usize) -> HashSet<String> {
    let p = palabras(texto);
    let mut set = HashSet::new();
    if p.len() < n {
        return set;
    }
    for i in 0..=p.len() - n {
        set.insert(p[i..i + n].join(" "));
    }
    set
}

/// Quita filas contaminadas: las que comparten algún n-grama con el
/// corpus de referencia (test set, Wikipedia, etc.).
///
/// Devuelve `(limpias, quitadas)`.
pub fn filtrar_contaminado(
    lineas: Vec<String>,
    campo: String,
    corpus: Vec<String>,
    n: usize,
) -> Result<(Vec<String>, usize), String> {
    if n == 0 {
        return Err("n debe ser >= 1".to_string());
    }
    let mut prohibidos: HashSet<String> = HashSet::new();
    for c in &corpus {
        // El corpus puede venir como texto plano o como JSONL.
        let texto = match serde_json::from_str::<Value>(c) {
            Ok(v) => texto_de(&v, &campo),
            Err(_) => c.clone(),
        };
        prohibidos.extend(ngramas(&texto, n));
    }

    let total = lineas.len();
    let mut limpias = Vec::with_capacity(total);
    for linea in lineas {
        let texto = match serde_json::from_str::<Value>(&linea) {
            Ok(v) => texto_de(&v, &campo),
            Err(_) => linea.clone(),
        };
        let gramas = ngramas(&texto, n);
        if gramas.is_disjoint(&prohibidos) {
            limpias.push(linea);
        }
    }
    let quitadas = total - limpias.len();
    Ok((limpias, quitadas))
}

/// Estadísticas de un dataset (JSON serializado).
pub fn estadisticas(lineas: Vec<String>, campo: String) -> Result<String, String> {
    let total = lineas.len();
    let mut largos = Vec::with_capacity(total);
    let mut vistos: HashSet<String> = HashSet::new();
    let mut repetidas = 0usize;
    let mut vacias = 0usize;
    for linea in &lineas {
        let v = serde_json::from_str::<Value>(linea).unwrap_or(Value::Null);
        let t = texto_de(&v, &campo);
        if t.trim().is_empty() {
            vacias += 1;
        }
        largos.push(t.chars().count());
        if !vistos.insert(t) {
            repetidas += 1;
        }
    }
    largos.sort_unstable();
    let mediana = if largos.is_empty() {
        0
    } else {
        largos[largos.len() / 2]
    };
    let promedio = if largos.is_empty() {
        0.0
    } else {
        largos.iter().sum::<usize>() as f64 / largos.len() as f64
    };
    let out = serde_json::json!({
        "total": total,
        "vacias": vacias,
        "repetidas": repetidas,
        "largo_min": largos.first().copied().unwrap_or(0),
        "largo_max": largos.last().copied().unwrap_or(0),
        "largo_mediana": mediana,
        "largo_promedio": promedio,
    });
    Ok(out.to_string())
}

/// Genera historias combinatorias (plantillas × personajes × lugares).
///
/// Es generación local determinista: sirve para crear datasets base y
/// para tests. La generación con un modelo se hace por API en Dart.
pub fn generar_historias(
    semillas: Vec<String>,
    personajes: Vec<String>,
    lugares: Vec<String>,
    max: usize,
) -> Result<Vec<String>, String> {
    let mut out = Vec::new();
    for lugar in &lugares {
        for personaje in &personajes {
            for semilla in &semillas {
                if out.len() >= max && max > 0 {
                    return Ok(out);
                }
                let historia = serde_json::json!({
                    "texto": format!(
                        "{personaje} llegó a {lugar}. {semilla} \
                         Al final, {personaje} entendió que todo cambiaría."
                    ),
                    "personaje": personaje,
                    "lugar": lugar,
                    "semilla": semilla,
                    "origen": "plantilla",
                });
                out.push(historia.to_string());
            }
        }
    }
    Ok(out)
}
