{
  Compiler settings shared by every unit of the Abby SDK.
  Include it right after the unit header, as $I Abby.inc.

  Portable units compile under Delphi (10.4 and later) and FreePascal 3.2 in
  Delphi mode. See CLAUDE.md for the rules that keep them portable.
}

{$IFDEF FPC}
  {$MODE DELPHI}
  {$H+}
  {$MODESWITCH ADVANCEDRECORDS}
{$ELSE}
  {$ZEROBASEDSTRINGS OFF}
{$ENDIF}

{$SCOPEDENUMS OFF}
