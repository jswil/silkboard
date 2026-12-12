import { describe, expect, it } from 'vitest';
import {
  LIMITS,
  cleanText,
  isSafeLink,
  validateBoardTitle,
  validateCardDescription,
  validateCardTitle,
  validateEmail,
} from '../index';

describe('cleanText', () => {
  it('removes control and bidi override characters', () => {
    expect(cleanText('  hello\u202Eevil\u0007 ')).toBe('helloevil');
  });
});

describe('title validation', () => {
  it('accepts and normalizes a normal title', () => {
    expect(validateBoardTitle('  Road   trip  ')).toEqual({ ok: true, value: 'Road trip' });
  });

  it('rejects empty and whitespace-only titles', () => {
    expect(validateBoardTitle('   ').ok).toBe(false);
    expect(validateBoardTitle('\u202E').ok).toBe(false);
  });

  it('rejects titles over the limit', () => {
    expect(validateCardTitle('x'.repeat(LIMITS.cardTitle + 1)).ok).toBe(false);
    expect(validateCardTitle('x'.repeat(LIMITS.cardTitle)).ok).toBe(true);
  });

  it('rejects non-string input', () => {
    expect(validateBoardTitle(42).ok).toBe(false);
    expect(validateBoardTitle(null).ok).toBe(false);
  });
});

describe('validateCardDescription', () => {
  it('keeps line breaks', () => {
    expect(validateCardDescription('a\nb')).toEqual({ ok: true, value: 'a\nb' });
  });

  it('rejects descriptions over the limit', () => {
    expect(validateCardDescription('x'.repeat(LIMITS.cardDescription + 1)).ok).toBe(false);
  });
});

describe('isSafeLink', () => {
  it.each(['https://example.com', 'http://example.com/a?b=c', 'mailto:a@b.co'])(
    'allows %s',
    (href) => expect(isSafeLink(href)).toBe(true),
  );

  it.each([
    'javascript:alert(1)',
    ' JavaScript:alert(1)',
    'data:text/html,<script>alert(1)</script>',
    'vbscript:msgbox',
    'file:///etc/passwd',
    'not a url',
  ])('blocks %s', (href) => expect(isSafeLink(href)).toBe(false));
});

describe('validateEmail', () => {
  it('normalizes case and whitespace', () => {
    expect(validateEmail(' Ana@Example.COM ')).toEqual({ ok: true, value: 'ana@example.com' });
  });

  it('rejects invalid addresses', () => {
    expect(validateEmail('nope').ok).toBe(false);
    expect(validateEmail(`${'a'.repeat(250)}@b.co`).ok).toBe(false);
  });
});
