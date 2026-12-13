#include "vertex_internal.hpp"

using namespace vertex_bridge;

extern "C" {

char* vt_normalize_save_path(const char* requested, const char* fallback)
{
    try
    {
        auto value = normalized_save_path(
            requested ? requested : "",
            fallback ? fallback : "");
        return ::strdup(value.c_str());
    }
    catch (...)
    {
        return nullptr;
    }
}

int vt_set_default_save_path(vt_session* session, const char* path)
{
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!path || !*path)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    try
    {
        std::string const trimmed = trim_ascii_whitespace(path);
        if (trimmed.empty())
        {
            set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
            return -1;
        }

        std::string pre_check = trimmed;
        if (pre_check == "~" || pre_check.rfind("~/", 0) == 0)
        {
            char const* home = std::getenv("HOME");
            if (home && *home)
                pre_check = std::string(home) + pre_check.substr(1);
        }
        {
            std::error_code pre_ec;
            auto const pre_st = fs::status(fs::path(pre_check), pre_ec);
            if (!pre_ec && !fs::is_directory(pre_st))
            {
                set_last_error(session, VT_ERR_DESTINATION_NOT_DIRECTORY, "La destinazione non è una cartella.");
                return -1;
            }
        }

        std::string const normalized = normalized_save_path(trimmed, "");
        if (normalized.empty())
        {
            set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
            return -1;
        }

        fs::path target(normalized);
        std::error_code ec;
        fs::create_directories(target, ec);
        if (ec)
        {
            set_last_error(session, VT_ERR_DESTINATION_NOT_WRITABLE, "La cartella di destinazione non è scrivibile.");
            return -1;
        }
        if (!fs::is_directory(target, ec) || ec)
        {
            set_last_error(session, VT_ERR_DESTINATION_NOT_DIRECTORY, "La destinazione non è una cartella.");
            return -1;
        }
        if (::access(target.c_str(), W_OK | X_OK) != 0)
        {
            set_last_error(session, VT_ERR_DESTINATION_NOT_WRITABLE, "La cartella di destinazione non è scrivibile.");
            return -1;
        }
        session->default_save_path = target.string();
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

char* vt_json_escape(const char* input)
{
    if (!input)
        return ::strdup("");
    try
    {
        auto escaped = json_escape(std::string(input));
        return ::strdup(escaped.c_str());
    }
    catch (...)
    {
        return ::strdup("");
    }
}

long long vt_eta_seconds(long long remaining_bytes, long long payload_rate)
{
    return static_cast<long long>(vertex::estimate_eta_seconds(remaining_bytes, payload_rate));
}

int vt_is_valid_utf8(const char* input)
{
    if (!input)
        return 0;
    return is_valid_utf8(std::string_view(input)) ? 1 : 0;
}

char* vt_peer_fingerprint_for_version(const char* version)
{
    try
    {
        return ::strdup(vertex::peer_fingerprint_from_version(
                            version ? std::string_view(version) : std::string_view())
                            .c_str());
    }
    catch (...)
    {
        return nullptr;
    }
}

void vt_free_string(char* value)
{
    std::free(value);
}

}
