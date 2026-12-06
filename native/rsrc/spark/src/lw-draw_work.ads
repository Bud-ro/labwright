with Lw.Graph_Work; use Lw.Graph_Work;

package Lw.Draw_Work with
  Pure,
  Always_Terminates
is

   type Draw_Flag is (Disabled_Flag, Error_Case, Hollow, Centre_Dot, Wire_Terminal, Glyph_Flag, Shell_Wrap, Label_Flag);

   function Bit (F : Draw_Flag) return U32 is
     (case F is
        when Disabled_Flag => 1,
        when Error_Case => 2,
        when Hollow => 4,
        when Centre_Dot => 8,
        when Wire_Terminal => 16,
        when Glyph_Flag => 32,
        when Shell_Wrap => 64,
        when Label_Flag => 128);

   type Part is (Whole, Backing, Text_Part, Arrow, Strip);

   function Code (P : Part) return U32 is (U32 (Part'Pos (P)));

   type Draw_Slot is record
      Disabled   : Boolean;
      Keep       : Boolean;
      Panel      : Boolean;
      Flags      : U32;
      Rect       : Maybe_Rect;
      Owner      : U32;
      Dims       : U16;
      Appearance : U32;
      Glyph_Head : U32;
      Glyph_Tail : U32;
      Glyph_Next : U32;
   end record with
     Convention => C;

   Blank_Draw_Slot : constant Draw_Slot :=
     (Disabled => False, Keep => False, Panel => False, Flags => 0, Rect => (False, (0, 0, 0, 0)), Owner => None,
      Dims => 0, Appearance => None, Glyph_Head => None, Glyph_Tail => None, Glyph_Next => None);

   type Draw_Slot_Array is array (Index range <>) of Draw_Slot;

end Lw.Draw_Work;
