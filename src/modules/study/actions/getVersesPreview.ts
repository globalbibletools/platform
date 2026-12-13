import * as z from "zod";
import { createServerFn } from "@tanstack/react-start";
import { FetchClient } from "@gracious.tech/fetch-client";
import { query } from "../../../db";
import { parseVerseId } from "../../../verse-utils";
import bookKeys from "../../../data/book-keys.json";

const requestSchema = z.object({
  verseIds: z.array(z.string()),
  code: z.string(),
});

const bibleClient = new FetchClient();

interface VersesPreviewResponse {
  verses: {
    id: string;
    original: string;
    translation: string;
  }[];
}

export const getVersesPreview = createServerFn({ method: "GET" })
  .inputValidator((input: unknown) => requestSchema.parse(input))
  .handler(async ({ data }): Promise<VersesPreviewResponse | null> => {
    const languageQuery = await query<{ bibleTranslationIds: string[] }>(
      `
        SELECT COALESCE("translation_ids", '{}') AS "bibleTranslationIds"
        FROM language
        WHERE code = $1
      `,
      [data.code],
    );
    const language = languageQuery.rows[0];
    if (!language) {
      return null;
    }

    const verseQuery = await query<{ id: string; text: string }>(
      `
        SELECT
          w.verse_id AS id,
          STRING_AGG(w.text, ' ' ORDER BY w.id) AS text
        FROM word AS w
        WHERE w.verse_id = ANY($1::text[])
        GROUP BY w.verse_id
      `,
      [data.verseIds],
    );

    const collection = await bibleClient.fetch_collection();
    const translations = await Promise.all(
      data.verseIds.map(async (verseId) => {
        const { bookId, chapterNumber, verseNumber } = parseVerseId(verseId);
        const bookKey = bookKeys[bookId - 1].toLowerCase();
        for (const translationId of language.bibleTranslationIds) {
          try {
            const book = await collection.bibles.fetch_book(
              translationId,
              bookKey,
              "txt",
            );
            const text = book.get_verse(chapterNumber, verseNumber, {
              attribute: false,
              verse_nums: false,
              headings: false,
              notes: false,
            });
            return { verseId, text };
          } catch {
            continue;
          }
        }

        return { verseId, text: "" };
      }),
    );

    return {
      verses: data.verseIds.map((verseId) => ({
        id: verseId,
        original: verseQuery.rows.find((v) => v.id === verseId)?.text ?? "",
        translation:
          translations.find((t) => t.verseId === verseId)?.text ?? "",
      })),
    };
  });
