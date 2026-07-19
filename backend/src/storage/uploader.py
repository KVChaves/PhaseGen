from pathlib import Path
from .supabase_client import get_client

BUCKET = "sprites"


def upload_image(local_path: str, dest_filename: str) -> str:
    """
    Faz upload de uma imagem para o bucket do Supabase Storage.
    Retorna a URL pública do arquivo.
    """
    client = get_client()
    path   = Path(local_path)

    with open(path, "rb") as f:
        data = f.read()

    client.storage.from_(BUCKET).upload(
        path=dest_filename,
        file=data,
        file_options={"content-type": "image/png", "upsert": "true"},
    )

    url = client.storage.from_(BUCKET).get_public_url(dest_filename)
    print(f"[Supabase] Upload: {dest_filename} → {url}")
    return url