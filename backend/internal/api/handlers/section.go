package handlers

import (
	"net/http"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/services"
)

// SectionHandler exposes a household's sections (plans/064).
type SectionHandler struct {
	service *services.SectionService
}

// NewSectionHandler creates a SectionHandler.
func NewSectionHandler(service *services.SectionService) *SectionHandler {
	return &SectionHandler{service: service}
}

// RegisterRoutes registers the section routes.
func (h *SectionHandler) RegisterRoutes(r chi.Router) {
	r.Get("/groups/{id}/sections", h.list)
	r.Post("/groups/{id}/sections", middleware.Hasty(h.create))
	r.Patch("/groups/{id}/sections/{sid}", middleware.Hasty(h.rename))
	r.Delete("/groups/{id}/sections/{sid}", middleware.Hasty(h.delete))
	r.Put("/groups/{id}/sections/{sid}/members", middleware.Hasty(h.setMembers))
	r.Post("/groups/{id}/sections/{sid}/members/me", middleware.Hasty(h.join))
	r.Delete("/groups/{id}/sections/{sid}/members/me", middleware.Hasty(h.leave))
	r.Put("/lists/{id}/section", middleware.Hasty(h.placeList))
}

func (h *SectionHandler) ids(w http.ResponseWriter, r *http.Request, withSection bool) (user, group, section uuid.UUID, ok bool) {
	if user = RequireUser(w, r); user == uuid.Nil {
		return
	}
	var err error
	if group, err = parseUUIDParam(r, "id"); err != nil {
		api.RespondError(w, err)
		return
	}
	if withSection {
		if section, err = parseUUIDParam(r, "sid"); err != nil {
			api.RespondError(w, err)
			return
		}
	}
	return user, group, section, true
}

func (h *SectionHandler) list(w http.ResponseWriter, r *http.Request) {
	user, group, _, ok := h.ids(w, r, false)
	if !ok {
		return
	}
	sections, err := h.service.List(r.Context(), user, group)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, map[string]any{"sections": sections})
}

type sectionNameRequest struct {
	Name string `json:"name"`
}

func (h *SectionHandler) create(w http.ResponseWriter, r *http.Request) {
	user, group, _, ok := h.ids(w, r, false)
	if !ok {
		return
	}
	var req sectionNameRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	section, err := h.service.Create(r.Context(), user, group, req.Name)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusCreated, section)
}

func (h *SectionHandler) rename(w http.ResponseWriter, r *http.Request) {
	user, group, section, ok := h.ids(w, r, true)
	if !ok {
		return
	}
	var req sectionNameRequest
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	renamed, err := h.service.Rename(r.Context(), user, group, section, req.Name)
	if err != nil {
		api.RespondError(w, err)
		return
	}
	api.RespondJSON(w, http.StatusOK, renamed)
}

func (h *SectionHandler) delete(w http.ResponseWriter, r *http.Request) {
	user, group, section, ok := h.ids(w, r, true)
	if !ok {
		return
	}
	respondNoContent(w, h.service.Delete(r.Context(), user, group, section))
}

func (h *SectionHandler) setMembers(w http.ResponseWriter, r *http.Request) {
	user, group, section, ok := h.ids(w, r, true)
	if !ok {
		return
	}
	var req struct {
		UserIDs []uuid.UUID `json:"user_ids"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	respondNoContent(w, h.service.SetMembers(r.Context(), user, group, section, req.UserIDs))
}

func (h *SectionHandler) join(w http.ResponseWriter, r *http.Request) {
	user, group, section, ok := h.ids(w, r, true)
	if !ok {
		return
	}
	respondNoContent(w, h.service.Join(r.Context(), user, group, section))
}

func (h *SectionHandler) leave(w http.ResponseWriter, r *http.Request) {
	user, group, section, ok := h.ids(w, r, true)
	if !ok {
		return
	}
	respondNoContent(w, h.service.Leave(r.Context(), user, group, section))
}

// placeList takes {"section_id": id} or {"section_id": null} (the whole
// household's).
func (h *SectionHandler) placeList(w http.ResponseWriter, r *http.Request) {
	user := RequireUser(w, r)
	if user == uuid.Nil {
		return
	}
	listID, err := parseUUIDParam(r, "id")
	if err != nil {
		api.RespondError(w, err)
		return
	}
	var req struct {
		SectionID *uuid.UUID `json:"section_id"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, err)
		return
	}
	respondNoContent(w, h.service.PlaceList(r.Context(), user, listID, req.SectionID))
}

func respondNoContent(w http.ResponseWriter, err error) {
	if err != nil {
		api.RespondError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
