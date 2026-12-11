/* Test-only inspection: read the CURRENT matrix, never reshape or redisplay.
   Excluded from the distributable patch.  Cache IDs are intentionally omitted. */
DEFUN ("nsc-test-current-glyphs", Fnsc_test_current_glyphs,
       Snsc_test_current_glyphs, 0, 0, 0,
       doc: /* Return a test snapshot of the selected window's current glyphs. */)
  (void)
{
  struct window *w = XWINDOW (selected_window);
  struct glyph_matrix *m = w->current_matrix;
  Lisp_Object rows = Qnil;
  if (!m) return Qnil;
  for (int r = 0; r < m->nrows; r++)
    {
      struct glyph_row *row = MATRIX_ROW (m, r);
      if (!row->enabled_p || !MATRIX_ROW_DISPLAYS_TEXT_P (row)) continue;
      Lisp_Object cells = Qnil;
      for (int j = 0; j < row->used[TEXT_AREA]; j++)
        {
          struct glyph *g = row->glyphs[TEXT_AREA] + j;
          Lisp_Object body = Qnil;
          if (g->type == COMPOSITE_GLYPH && g->u.cmp.automatic)
            {
              Lisp_Object gs = composition_gstring_from_id (g->u.cmp.id);
              ptrdiff_t origin = g->charpos - LGLYPH_FROM
                (LGSTRING_GLYPH (gs, g->slice.cmp.from));
              for (int k = g->slice.cmp.from; k <= g->slice.cmp.to; k++)
                {
                  Lisp_Object v = Fcopy_sequence (LGSTRING_GLYPH (gs, k));
                  LGLYPH_SET_FROM (v, LGLYPH_FROM (v) + origin);
                  LGLYPH_SET_TO (v, LGLYPH_TO (v) + origin);
                  body = Fcons (v, body);
                }
              body = Fnreverse (body);
            }
          else if (g->type == CHAR_GLYPH) body = make_fixnum (g->u.ch);
          else if (g->type == COMPOSITE_GLYPH) body = make_fixnum (g->u.cmp.id);
          Lisp_Object cell = make_nil_vector (7);
          ASET (cell, 0, make_fixnum (g->charpos));
          ASET (cell, 1, make_fixnum (g->type));
          ASET (cell, 2, make_fixnum (g->pixel_width));
          ASET (cell, 3, make_fixnum (g->face_id));
          ASET (cell, 4, make_fixnum (g->voffset));
          ASET (cell, 5, make_fixnum (g->resolved_level));
          ASET (cell, 6, body);
          cells = Fcons (cell, cells);
        }
      rows = Fcons (list4 (make_fixnum (row->x), make_fixnum (row->y),
                          make_fixnum (row->height), Fnreverse (cells)), rows);
    }
  return Fnreverse (rows);
}
