#include "vertex_internal.hpp"

using namespace vertex_bridge;

extern "C" {

int vt_last_error_code(vt_session* session)
{
    if (!session)
        return VT_ERR_NONE;
    VT_LOCK_SESSION(session);
    // Read-only by contract: vt_last_error clears both the message and the
    // code, so callers must read the code first.
    return session->last_error_code;
}

char* vt_error_message(int code)
{
    char const* message = nullptr;
    switch (code)
    {
    case VT_ERR_UNKNOWN:
        message = "Errore sconosciuto";
        break;
    case VT_ERR_INVALID_PARAMS:
        message = "Parametri non validi";
        break;
    case VT_ERR_TORRENT_NOT_FOUND:
        message = "Torrent non trovato";
        break;
    case VT_ERR_UNSUPPORTED_COMMAND:
        message = "Comando non supportato";
        break;
    case VT_ERR_MAGNET_URI_TOO_LONG:
        message = "Magnet URI exceeds maximum size";
        break;
    case VT_ERR_TORRENT_PATH_NOT_REGULAR:
        message = "Torrent path is not a regular file";
        break;
    case VT_ERR_TORRENT_STAT_FAILED:
        message = "Cannot stat torrent file";
        break;
    case VT_ERR_TORRENT_FILE_TOO_LARGE:
        message = "Torrent file exceeds maximum size";
        break;
    case VT_ERR_TRACKER_URL_TOO_LONG:
        message = "URL del tracker troppo lungo";
        break;
    case VT_ERR_TRACKER_URL_INVALID:
        message = "URL del tracker non valido";
        break;
    case VT_ERR_TOO_MANY_TRACKERS:
        message = "Troppi tracker";
        break;
    case VT_ERR_METADATA_UNAVAILABLE:
        message = "Metadati non disponibili";
        break;
    case VT_ERR_DESTINATION_NOT_DIRECTORY:
        message = "La destinazione non è una cartella.";
        break;
    case VT_ERR_DESTINATION_NOT_WRITABLE:
        message = "La cartella di destinazione non è scrivibile.";
        break;
    case VT_ERR_FILE_EXISTS_IN_DESTINATION:
        message = "Esiste già un file con lo stesso nome nella cartella di destinazione.";
        break;
    case VT_ERR_PROXY_HOST_INVALID:
        message = "Host proxy non valido";
        break;
    case VT_ERR_PROXY_PORT_INVALID:
        message = "Porta proxy fuori intervallo (1–65535).";
        break;
    case VT_ERR_NAME_INVALID:
        message = "Nome non valido.";
        break;
    case VT_ERR_RENAME_IN_PROGRESS:
        message = "Rinomina già in corso.";
        break;
    default:
        return nullptr;
    }
    try
    {
        return ::strdup(message);
    }
    catch (...)
    {
        return nullptr;
    }
}

char* vt_last_error(vt_session* session)
{
    if (!session)
        return nullptr;
    VT_LOCK_SESSION(session);
    try
    {
        auto text = session->last_error;
        session->last_error.clear();
        session->last_error_code = VT_ERR_NONE;
        return ::strdup(text.c_str());
    }
    catch (...)
    {
        // No exception may escape across extern "C", not even bad_alloc
        // from copying the message (strdup failing returns nullptr too).
        return nullptr;
    }
}

}
