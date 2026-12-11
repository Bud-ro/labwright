with Lw.Icon_Edits;
with Lw.Row_Places; use Lw.Row_Places;
with Lw.Imports;
with Lw.Declared_Layouts; use Lw.Declared_Layouts;
with Lw.Declared_Write;   use Lw.Declared_Write;
with Lw.Declared_Tags;    use Lw.Declared_Tags;
with Lw.Declared_Decode;  use Lw.Declared_Decode;
with Lw.Maps;
with Lw.Heap_Write;

package body Lw.Declared_Encode is

   Picture_Png_Head : constant := 13;
   Picture_Mng_Head : constant := 28;
   Half             : constant := 2;
   Word             : constant := 4;
   Emf_Header_Type  : constant := 1;
   Emf_Fixed_Head   : constant := 88;
   Emf_Record_Head  : constant := 8;
   Max_Top          : constant := 1;

   function Field_Of (Image : Row_Image; T : Table_Id; Slot : Natural) return U32 with
     Global => null
   is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot < Ps.Count and then Readable (Ps.Items (Slot)) then
         return Get (Image, Ps.Items (Slot));
      end if;
      return 0;
   end Field_Of;

   function Span_Of (Image : Row_Image; T : Table_Id; Slot : Natural) return Span with
     Global => null
   is
      Ps : constant Place_Desc := Places (T);
   begin
      if Slot < Ps.Count and then Fits (Max_Row, Ps.Items (Slot).Offset, Span_Size) then
         return Get_Span (Image, Ps.Items (Slot).Offset);
      end if;
      return Empty;
   end Span_Of;

   function Rows_First (Image : Row_Image; T : Table_Id; Slot : Natural) return Big is
     (Big (Span_Of (Image, T, Slot).First));

   function Rows_Count (Image : Row_Image; T : Table_Id; Slot : Natural) return Big is
     (Big (Span_Of (Image, T, Slot).Len));

   function In_Range (First : Big; N : Big; Len : Big) return Boolean is
     (First >= 0 and then N >= 0 and then First <= Len and then N <= Len - First);

   procedure Crc_Of (Target : Byte_Array; S : Sink; From : Big; Value : out U32) with
     Pre => Target'First = 0 and then S.Pos in 0 .. Pos_Cap
   is
   begin
      Value := 0;
      if S.Writing and then From in 0 .. S.Pos and then S.Pos <= Target'Length then
         Lw.Imports.Crc32 (Target, From, S.Pos - From, Value);
      end if;
   end Crc_Of;

   procedure Picture
     (Image : Row_Image; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Store'First = 0
       and then Target'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Form    : constant U32 := Field_Of (Image, T_Picture, Form_Slot);
      Is_Png  : constant Boolean := Form = Form_Code (Picture_Form'Pos (Png));
      First   : constant Big := Rows_First (Image, T_Picture, Picture_Slot (F_Chunks));
      N       : constant Big := Rows_Count (Image, T_Picture, Picture_Slot (F_Chunks));
      Head_At : Big;
      Crc     : U32;
      Chunk   : Row_Image;
      Data    : Span;
      Start   : Big;
      Type_At : Big;
   begin
      if not Is_Png and then Form /= Form_Code (Picture_Form'Pos (Mng)) then
         S.Ok := False;
         return;
      end if;
      Put_Int (Target, S, Be32, (if Is_Png then Png_Lead else Mng_Lead));
      Put_Int (Target, S, Be32, Signature_Tail);
      Put_Int (Target, S, Be32, (if Is_Png then Picture_Png_Head else Picture_Mng_Head));
      Head_At := S.Pos;
      Put_Int (Target, S, Be32, (if Is_Png then Ihdr else Mhdr));
      Write ((if Is_Png then Png_Head else Mng_Head), T_Picture, 0, Image, Pool, Words, Texts, Store, Where, Base, Target,
             Marks, S);
      Crc_Of (Target, S, Head_At, Crc);
      Put_Int (Target, S, Be32, Crc);
      if not In_Range (First, N, Count (Where, T_Picture_Chunk)) then
         S.Ok := False;
         return;
      end if;
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         exit when not S.Ok;
         Chunk := Load (Store, Where, T_Picture_Chunk, First + K);
         Data := Span_Of (Chunk, T_Picture_Chunk, Picture_Chunk_Slot (F_Data));
         Start := S.Pos;
         Put_Int (Target, S, Be32, Data.Len);
         Type_At := S.Pos;
         Put_Int (Target, S, Be32, Field_Of (Chunk, T_Picture_Chunk, Picture_Chunk_Slot (F_Type)));
         Put_Span (Target, S, Pool, Data);
         Crc_Of (Target, S, Type_At, Crc);
         Put_Int (Target, S, Be32, Crc);
         Mark (Marks, S, Base, T_Picture_Chunk, First + K, Start, S.Pos - Start);
      end loop;
   end Picture;

   procedure Rest_Field
     (Image : Row_Image; T : Table_Id; Slot : Natural; Row : Big; Pool : Byte_Array; Base : Big;
      Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Recording = S'Old.Recording and then S.Writing = S'Old.Writing
   is
      Start : constant Big := S.Pos;
   begin
      Put_Span (Target, S, Pool, Span_Of (Image, T, Slot));
      Mark_Slot (Marks, S, Base, T, Slot, Row, Start);
   end Rest_Field;

   procedure Bookmarks
     (Image : Row_Image; Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Value   : constant Big := Big (Field_Of (Image, T_Text_Block, Text_Block_Slot (F_Value)));
      T_First : constant Big := Rows_First (Image, T_Text_Block, Text_Block_Slot (F_Texts));
      T_Count : constant Big := Rows_Count (Image, T_Text_Block, Text_Block_Slot (F_Texts));
      W_First : constant Big := Rows_First (Image, T_Text_Block, Text_Block_Slot (F_Words));
      W_Count : constant Big := Rows_Count (Image, T_Text_Block, Text_Block_Slot (F_Words));
      Second  : Big;
      Start   : Big;
   begin
      if Value > T_Count or else not In_Range (T_First, T_Count, Texts'Length)
        or else not In_Range (W_First, W_Count, Words'Length) or else W_Count /= 2 * Value + (T_Count - Value)
      then
         S.Ok := False;
         return;
      end if;
      Second := T_Count - Value;
      Start := S.Pos;
      Put_Int (Target, S, Be32, U32 (Value));
      Mark_Slot (Marks, S, Base, T_Text_Block, Text_Block_Slot (F_Value), Row, Start);
      for I in 0 .. Value - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         Element (Element_Word, T_Word, W_First + 2 * I, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         Element (Element_Word, T_Word, W_First + 2 * I + 1, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         Element (Element_Counted, T_Text, T_First + I, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      end loop;
      Put_Int (Target, S, Be32, U32 (Second));
      for I in 0 .. Second - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         Element (Element_Word, T_Word, W_First + 2 * Value + I, Pool, Words, Texts, Store, Where, Base, Target, Marks,
                  S);
         Element (Element_Counted, T_Text, T_First + Value + I, Pool, Words, Texts, Store, Where, Base, Target, Marks,
                  S);
      end loop;
      Rest_Field (Image, T_Text_Block, Text_Block_Slot (F_Rest), Row, Pool, Base, Target, Marks, S);
   end Bookmarks;

   procedure Variant_Body
     (Row : Big; Nested : Boolean; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Types : Type_Array; Deviations : Deviation_Array; Type_Dev : U32_Array; Pools : Pool_Array;
      Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink; Attributes : out Big)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Types'First = 0
       and then Deviations'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
       and then (if S.Ok then Attributes in 0 .. Count (Where, T_Variant) - Row - 1 and then Row in 0 .. Count (Where, T_Variant) - 1)
   is
      Writing_0   : constant Boolean := S.Writing;
      Recording_0 : constant Boolean := S.Recording;
      Image       : Row_Image;
      P           : Type_Pool_Row;
      Pool_First  : Big;
      First       : Big;
      Start       : Big;
   begin
      Attributes := 0;
      if Row not in 0 .. Count (Where, T_Variant) - 1 then
         S.Ok := False;
         return;
      end if;
      Image := Load (Store, Where, T_Variant, Row);
      First := Rows_First (Image, T_Variant, Variant_Slot (F_Attributes));
      Attributes := Rows_Count (Image, T_Variant, Variant_Slot (F_Attributes));
      Pool_First := Rows_First (Image, T_Variant, Variant_Slot (F_Pool));
      if (Nested and then Attributes /= 0) or else Rows_Count (Image, T_Variant, Variant_Slot (F_Pool)) /= 1
        or else Pool_First not in Pools'Range
        or else (Attributes /= 0 and then (First /= Row + 1 or else not In_Range (First, Attributes, Count (Where, T_Variant))))
      then
         Attributes := 0;
         S.Ok := False;
         return;
      end if;
      P := Pools (Pool_First);
      if P.Grammar /= Code (Variant_Grammar) or else P.Top_Count > Max_Top
        or else not In_Range (Big (P.Top_First), Big (P.Top_Count), Words'Length)
      then
         Attributes := 0;
         S.Ok := False;
         return;
      end if;
      Put_Int (Target, S, Be32, Field_Of (Image, T_Variant, Variant_Slot (F_Version)));
      Put_Int (Target, S, Be32, P.Types_Count);
      Encode_Run
        (Types, Words, Texts, Pool, Deviations, Type_Dev, Big (P.Types_First), Big (P.Types_Count), Variant_Grammar, Base,
         Target, Marks, S);
      S.Writing := Writing_0;
      S.Recording := Recording_0;
      Lw.Maps.Put_Packed (Target, S, P.Top_Count);
      for I in Big (P.Top_First) .. Big (P.Top_First) + Big (P.Top_Count) - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = Writing_0 and then S.Recording = Recording_0);
         Start := S.Pos;
         Lw.Maps.Put_Packed (Target, S, Words (I).Value);
         Mark (Marks, S, Base, T_Word, I, Start, S.Pos - Start);
      end loop;
      Put_Span (Target, S, Pool, Span_Of (Image, T_Variant, Variant_Slot (F_Data)));
      if Rows_Count (Image, T_Variant, Variant_Slot (F_Edits)) = 1 then
         Lw.Icon_Edits.Encode
           (Rows_First (Image, T_Variant, Variant_Slot (F_Edits)), Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      elsif Rows_Count (Image, T_Variant, Variant_Slot (F_Edits)) /= 0 then
         S.Ok := False;
      end if;
      Put_Span (Target, S, Pool, Span_Of (Image, T_Variant, Variant_Slot (F_Classed)));
      Put_Int (Target, S, Be32, U32 (Attributes));
      if not S.Ok then
         Attributes := 0;
      end if;
   end Variant_Body;

   procedure Variant
     (Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array; Where : Region_Map;
      Types : Type_Array; Deviations : Deviation_Array; Type_Dev : U32_Array; Pools : Pool_Array; Base : Big;
      Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Types'First = 0
       and then Deviations'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Attributes : Big;
      Inner      : Big;
      Child_At   : Big;
      Name       : Span;
   begin
      Variant_Body
        (Row, False, Pool, Words, Texts, Store, Where, Types, Deviations, Type_Dev, Pools, Base, Target, Marks, S,
         Attributes);
      if not S.Ok then
         return;
      end if;
      for K in 1 .. Attributes loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         Name := Span_Of (Load (Store, Where, T_Variant, Row + K), T_Variant, Variant_Slot (F_Name));
         Put_Int (Target, S, Be32, Name.Len);
         Put_Span (Target, S, Pool, Name);
         Child_At := S.Pos;
         Variant_Body
           (Row + K, True, Pool, Words, Texts, Store, Where, Types, Deviations, Type_Dev, Pools, Base, Target, Marks, S,
            Inner);
         if Inner /= 0 then
            S.Ok := False;
         end if;
         Mark (Marks, S, Base, T_Variant, Row + K, Child_At, S.Pos - Child_At);
         exit when not S.Ok;
      end loop;
   end Variant;

   procedure Tag_Entry
     (Row : Big; Frame : U32; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Types : Type_Array; Deviations : Deviation_Array; Type_Dev : U32_Array; Pools : Pool_Array;
      Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Types'First = 0
       and then Deviations'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Sound (S, Marks)
       and then Row in 0 .. Count (Where, T_Tag_Entry) - 1,
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Image   : constant Row_Image := Load (Store, Where, T_Tag_Entry, Row);
      Name    : constant Span := Span_Of (Image, T_Tag_Entry, Tag_Entry_Slot (F_Name));
      Value   : constant Span := Span_Of (Image, T_Tag_Entry, Tag_Entry_Slot (F_Value));
      V_First : constant Big := Rows_First (Image, T_Tag_Entry, Tag_Entry_Slot (F_Variant));
      V_Count : constant Big := Rows_Count (Image, T_Tag_Entry, Tag_Entry_Slot (F_Variant));
      Start   : constant Big := S.Pos;
      Tail    : Big;
      Variant_At : Big;
   begin
      Put_Int (Target, S, Be32, Name.Len);
      Put_Span (Target, S, Pool, Name);
      if V_Count /= 0 then
         if V_Count /= 1 or else Value.Len /= 0 then
            S.Ok := False;
            return;
         end if;
         if Frame = Form_Code (Framing'Pos (Length_Framed)) then
            Tail := S.Pos;
            Put_Int (Target, S, Be32, 0);
            Variant_At := S.Pos;
            Variant (V_First, Pool, Words, Texts, Store, Where, Types, Deviations, Type_Dev, Pools, Base, Target, Marks, S);
            Mark (Marks, S, Base, T_Variant, V_First, Variant_At, S.Pos - Variant_At);
            Patch_Tail (Target, S, Tail, Be32);
         elsif Frame = Form_Code (Framing'Pos (Bare)) then
            Variant_At := S.Pos;
            Variant (V_First, Pool, Words, Texts, Store, Where, Types, Deviations, Type_Dev, Pools, Base, Target, Marks, S);
            Mark (Marks, S, Base, T_Variant, V_First, Variant_At, S.Pos - Variant_At);
         else
            S.Ok := False;
            return;
         end if;
         Mark (Marks, S, Base, T_Tag_Entry, Row, Start, S.Pos - Start);
         return;
      end if;
      if Frame = Form_Code (Framing'Pos (Length_Framed)) then
         Put_Int (Target, S, Be32, Value.Len);
      elsif Frame = Form_Code (Framing'Pos (Self_Length)) then
         Put_Int (Target, S, Be32, Value.Len + Word);
      elsif Frame /= Form_Code (Framing'Pos (Bare)) then
         S.Ok := False;
         return;
      end if;
      Put_Span (Target, S, Pool, Value);
      Mark (Marks, S, Base, T_Tag_Entry, Row, Start, S.Pos - Start);
   end Tag_Entry;

   procedure Tag_Store
     (Image : Row_Image; Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Types : Type_Array; Deviations : Deviation_Array; Type_Dev : U32_Array; Pools : Pool_Array;
      Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Types'First = 0
       and then Deviations'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      E_First : constant Big := Rows_First (Image, T_Tag_Store, Tag_Store_Slot (F_Entries));
      E_Count : constant Big := Rows_Count (Image, T_Tag_Store, Tag_Store_Slot (F_Entries));
      O_First : constant Big := Rows_First (Image, T_Tag_Store, Tag_Store_Slot (F_Objects));
      O_Count : constant Big := Rows_Count (Image, T_Tag_Store, Tag_Store_Slot (F_Objects));
      Frame   : constant U32 := Field_Of (Image, T_Tag_Store, Tag_Store_Slot (F_Framing));
      Done    : Big := 0;
      Tags    : Big;
   begin
      if not In_Range (E_First, E_Count, Count (Where, T_Tag_Entry)) then
         S.Ok := False;
         return;
      end if;
      if Field_Of (Image, T_Tag_Store, Form_Slot) = Form_Code (Tag_Store_Form'Pos (Diagram_Tags)) then
         if not In_Range (O_First, O_Count, Words'Length) or else O_Count mod 2 /= 0 then
            S.Ok := False;
            return;
         end if;
         Put_Int (Target, S, Be32, U32 (O_Count / 2));
         for I in 0 .. O_Count / 2 - 1 loop
            pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                   and then S.Recording = S'Loop_Entry.Recording and then Done in 0 .. E_Count);
            exit when not S.Ok;
            Element (Element_Word, T_Word, O_First + 2 * I, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
            Element (Element_Word, T_Word, O_First + 2 * I + 1, Pool, Words, Texts, Store, Where, Base, Target, Marks,
                     S);
            Tags := Big (Words (O_First + 2 * I + 1).Value);
            if Done + Tags > E_Count then
               S.Ok := False;
            else
               for K in 0 .. Tags - 1 loop
                  pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                         and then S.Recording = S'Loop_Entry.Recording);
                  Tag_Entry
                    (E_First + Done + K, Frame, Pool, Words, Texts, Store, Where, Types, Deviations, Type_Dev, Pools, Base,
                     Target, Marks, S);
               end loop;
               Done := Done + Tags;
            end if;
         end loop;
         if Done /= E_Count then
            S.Ok := False;
            return;
         end if;
      else
         Put_Int (Target, S, Be32, U32 (E_Count));
         for K in 0 .. E_Count - 1 loop
            pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                   and then S.Recording = S'Loop_Entry.Recording);
            Tag_Entry
              (E_First + K, Frame, Pool, Words, Texts, Store, Where, Types, Deviations, Type_Dev, Pools, Base, Target,
               Marks, S);
         end loop;
      end if;
      Rest_Field (Image, T_Tag_Store, Tag_Store_Slot (F_Rest), Row, Pool, Base, Target, Marks, S);
   end Tag_Store;

   procedure Metafile
     (Image : Row_Image; Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Head_Rest : constant Span := Span_Of (Image, T_Metafile, Metafile_Slot (F_Header_Rest));
      First     : constant Big := Rows_First (Image, T_Metafile, Metafile_Slot (F_Records));
      N         : constant Big := Rows_Count (Image, T_Metafile, Metafile_Slot (F_Records));
      Rec       : Row_Image;
      Part      : Span;
      Info      : Span;
      Bits      : Span;
      Meta      : Span;
      W_First   : Big;
      W_Count   : Big;
      Size      : Big;
      Start     : Big;
      Part_At   : Big;
   begin
      if not In_Range (First, N, Count (Where, T_Metafile_Record)) then
         S.Ok := False;
         return;
      end if;
      Put_Int (Target, S, Le32, Emf_Header_Type);
      Put_Int (Target, S, Le32, Head_Rest.Len + Emf_Fixed_Head);
      Write (Metafile_Head, T_Metafile, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      Start := S.Pos;
      Put_Span (Target, S, Pool, Head_Rest);
      Mark_Slot (Marks, S, Base, T_Metafile, Metafile_Slot (F_Header_Rest), Row, Start);
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         exit when not S.Ok;
         Rec := Load (Store, Where, T_Metafile_Record, First + K);
         Part := Span_Of (Rec, T_Metafile_Record, Metafile_Record_Slot (F_Parameters));
         Info := Span_Of (Rec, T_Metafile_Record, Metafile_Record_Slot (F_Bitmap_Info));
         Bits := Span_Of (Rec, T_Metafile_Record, Metafile_Record_Slot (F_Bits));
         Meta := Span_Of (Rec, T_Metafile_Record, Metafile_Record_Slot (F_Windows_Metafile));
         W_First := Rows_First (Rec, T_Metafile_Record, Metafile_Record_Slot (F_Words));
         W_Count := Rows_Count (Rec, T_Metafile_Record, Metafile_Record_Slot (F_Words));
         Size := Emf_Record_Head + Word * W_Count + Big (Info.Len) + Big (Bits.Len) + Big (Meta.Len) + Big (Part.Len);
         if not In_Range (W_First, W_Count, Words'Length) or else Size > U32_Last then
            S.Ok := False;
            return;
         end if;
         Start := S.Pos;
         Put_Int (Target, S, Le32, Field_Of (Rec, T_Metafile_Record, Metafile_Record_Slot (F_Type)));
         Mark_Slot (Marks, S, Base, T_Metafile_Record, Metafile_Record_Slot (F_Type), First + K, Start);
         Put_Int (Target, S, Le32, U32 (Size));
         for J in 0 .. W_Count - 1 loop
            pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                   and then S.Recording = S'Loop_Entry.Recording);
            Element (Element_Little_Word, T_Word, W_First + J, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         end loop;
         Part_At := S.Pos;
         Put_Span (Target, S, Pool, Info);
         Mark_Slot (Marks, S, Base, T_Metafile_Record, Metafile_Record_Slot (F_Bitmap_Info), First + K, Part_At);
         Part_At := S.Pos;
         Put_Span (Target, S, Pool, Bits);
         Mark_Slot (Marks, S, Base, T_Metafile_Record, Metafile_Record_Slot (F_Bits), First + K, Part_At);
         Part_At := S.Pos;
         Put_Span (Target, S, Pool, Meta);
         Mark_Slot (Marks, S, Base, T_Metafile_Record, Metafile_Record_Slot (F_Windows_Metafile), First + K, Part_At);
         Part_At := S.Pos;
         Put_Span (Target, S, Pool, Part);
         Mark_Slot (Marks, S, Base, T_Metafile_Record, Metafile_Record_Slot (F_Parameters), First + K, Part_At);
         Mark (Marks, S, Base, T_Metafile_Record, First + K, Start, S.Pos - Start);
      end loop;
      Rest_Field (Image, T_Metafile, Metafile_Slot (F_Rest), Row, Pool, Base, Target, Marks, S);
   end Metafile;

   Code_Table_Head : constant := 20;
   Code_List_Head  : constant := 8;
   Code_Fixup_Len  : constant := 12;
   Code_Zero_Words : constant := 8;

   procedure Code_Fixup_List
     (First, N : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array; Where : Region_Map;
      Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
   begin
      if not In_Range (First, N, Count (Where, T_Code_Fixup)) or else N > U32_Last then
         S.Ok := False;
         return;
      end if;
      Put_Int (Target, S, Le32, U32 (N));
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         exit when not S.Ok;
         Element (Code_Fixup, T_Code_Fixup, First + K, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      end loop;
   end Code_Fixup_List;

   function Code_List_Bytes (T : Stored; Slot : Natural; First : Big; N : Big; Store : Byte_Array; Where : Region_Map)
      return Big
   with
     Pre  => First >= 0 and then N >= 0 and then N <= Count (Where, T) and then First <= Count (Where, T) - N,
     Post => Code_List_Bytes'Result in 0 .. U32_Last + 1
   is
      Sum : Big := 0;
   begin
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Sum in 0 .. U32_Last);
         Sum := Sum + Code_List_Head + Code_Fixup_Len * Rows_Count (Load (Store, Where, T, First + K), T, Slot);
         if Sum > U32_Last then
            return U32_Last + 1;
         end if;
      end loop;
      return Sum;
   end Code_List_Bytes;

   procedure Code_Texts
     (T_First, T_Count : Big; Pool : Byte_Array; Texts : Text_Array; Base : Big; Target : in out Byte_Array;
      Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Texts'First = 0 and then Sound (S, Marks)
       and then In_Range (T_First, T_Count, Texts'Length),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Text   : Span;
      At_Row : Big;
   begin
      Put_Int (Target, S, Le32, U32 (T_Count));
      for K in 0 .. T_Count - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         Text := Texts (T_First + K).Content;
         At_Row := S.Pos;
         Put_Int (Target, S, Le32, Text.Len);
         Put_Span (Target, S, Pool, Text);
         Mark (Marks, S, Base, T_Text, T_First + K, At_Row, S.Pos - At_Row);
         Put_Zeros (Target, S, (Word - Big (Text.Len) mod Word) mod Word);
      end loop;
   end Code_Texts;

   procedure Code_Regions
     (Image : Row_Image; Row, Start, Width : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array;
      Store : Byte_Array; Where : Region_Map; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array;
      S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks)
       and then Width in Word .. 2 * Word and then Start in 0 .. Pos_Cap,
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      R_First : constant Big := Rows_First (Image, T_Code, Code_Slot (F_Regions));
      R_Count : constant Big := Rows_Count (Image, T_Code, Code_Slot (F_Regions));
      I_First : constant Big := Rows_First (Image, T_Code, Code_Slot (F_Imports));
      I_Count : constant Big := Rows_Count (Image, T_Code, Code_Slot (F_Imports));
      T_First : constant Big := Rows_First (Image, T_Code, Code_Slot (F_Texts));
      T_Count : constant Big := Rows_Count (Image, T_Code, Code_Slot (F_Texts));
      Table_At : constant Big := Big (Field_Of (Image, T_Code, Code_Slot (F_Table_At)));
      Trailer : Big;
      Elem    : Row_Image;
      At_Row  : Big;
   begin
      if R_Count = 0 or else not In_Range (R_First, R_Count, Count (Where, T_Code_Region))
        or else not In_Range (I_First, I_Count, Count (Where, T_Code_Import))
        or else not In_Range (T_First, T_Count, Texts'Length)
      then
         S.Ok := False;
         return;
      end if;
      Trailer := Table_At + Code_Table_Head + Word * R_Count
        + Code_List_Bytes (T_Code_Import, Code_Import_Slot (F_Fixups), I_First, I_Count, Store, Where)
        + Code_List_Bytes (T_Code_Region, Code_Region_Slot (F_Fixups), R_First, R_Count, Store, Where);
      if Trailer > U32_Last then
         S.Ok := False;
         return;
      end if;
      Write (Code_Words, T_Code, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      Put_Zeros (Target, S, Width);
      Put_Int (Target, S, Le32, U32 (Trailer));
      Put_Zeros (Target, S, Width - Word);
      Put_Zeros (Target, S, Big (Field_Of (Image, T_Code, Code_Slot (F_Fill))));
      for K in 0 .. R_Count - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         exit when not S.Ok;
         if Big (Field_Of (Load (Store, Where, T_Code_Region, R_First + K), T_Code_Region, Code_Region_Slot (F_Offset)))
           /= S.Pos - Start
         then
            S.Ok := False;
            return;
         end if;
         Element (Code_Region_Bytes, T_Code_Region, R_First + K, Pool, Words, Texts, Store, Where, Base, Target, Marks,
                  S);
      end loop;
      if Table_At /= S.Pos - Start then
         S.Ok := False;
         return;
      end if;
      Put_Int (Target, S, Le32, Code_Table_Mark);
      Put_Int (Target, S, Le32, U32 (I_Count));
      Put_Int (Target, S, Le32, U32 (R_Count));
      Put_Zeros (Target, S, Code_Zero_Words);
      for K in 0 .. R_Count - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         Put_Int (Target, S, Le32,
                  Field_Of (Load (Store, Where, T_Code_Region, R_First + K), T_Code_Region, Code_Region_Slot (F_Offset)));
      end loop;
      for K in 0 .. I_Count - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         exit when not S.Ok;
         Elem := Load (Store, Where, T_Code_Import, I_First + K);
         At_Row := S.Pos;
         Write (Code_Import_Head, T_Code_Import, I_First + K, Elem, Pool, Words, Texts, Store, Where, Base, Target, Marks,
                S);
         Code_Fixup_List (Rows_First (Elem, T_Code_Import, Code_Import_Slot (F_Fixups)),
                          Rows_Count (Elem, T_Code_Import, Code_Import_Slot (F_Fixups)), Pool, Words, Texts, Store, Where, Base,
                          Target, Marks, S);
         Mark (Marks, S, Base, T_Code_Import, I_First + K, At_Row, S.Pos - At_Row);
      end loop;
      for K in 0 .. R_Count - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         exit when not S.Ok;
         Elem := Load (Store, Where, T_Code_Region, R_First + K);
         Put_Int (Target, S, Le32, Field_Of (Elem, T_Code_Region, Code_Region_Slot (F_Offset)));
         Code_Fixup_List (Rows_First (Elem, T_Code_Region, Code_Region_Slot (F_Fixups)),
                          Rows_Count (Elem, T_Code_Region, Code_Region_Slot (F_Fixups)), Pool, Words, Texts, Store, Where, Base,
                          Target, Marks, S);
      end loop;
      if Trailer /= S.Pos - Start then
         S.Ok := False;
         return;
      end if;
      Put_Int (Target, S, Be32, Code_Trailer_Magic);
      At_Row := S.Pos;
      Put_Int (Target, S, Le32, Field_Of (Image, T_Code, Code_Slot (F_Trailer_Unknown4)));
      Mark_Slot (Marks, S, Base, T_Code, Code_Slot (F_Trailer_Unknown4), Row, At_Row);
      Put_Zeros (Target, S, 2 * Width);
      Put_Int (Target, S, Le32, U32 (Trailer));
      Put_Zeros (Target, S, Width - Word);
      Code_Texts (T_First, T_Count, Pool, Texts, Base, Target, Marks, S);
   end Code_Regions;

   procedure Code_Lists
     (Image : Row_Image; Row, Start, Width : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array;
      Store : Byte_Array; Where : Region_Map; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array;
      S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks)
       and then Width in Word .. 2 * Word and then Start in 0 .. Pos_Cap,
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      R_First  : constant Big := Rows_First (Image, T_Code, Code_Slot (F_Regions));
      R_Count  : constant Big := Rows_Count (Image, T_Code, Code_Slot (F_Regions));
      T_First  : constant Big := Rows_First (Image, T_Code, Code_Slot (F_Texts));
      T_Count  : constant Big := Rows_Count (Image, T_Code, Code_Slot (F_Texts));
      Table_At : constant Big := Big (Field_Of (Image, T_Code, Code_Slot (F_Table_At)));
      Entries  : constant Span := Span_Of (Image, T_Code, Code_Slot (F_Entries));
      Pages    : constant Span := Span_Of (Image, T_Code, Code_Slot (F_Pages));
      Fill     : constant Big := Big (Field_Of (Image, T_Code, Code_Slot (F_Fill)));
      Tail     : constant Big := Big (Field_Of (Image, T_Code, Code_Slot (F_Trailer_Fill)));
      Counted  : constant U32 := Field_Of (Image, T_Code, Code_Slot (F_Counted));
      Trailer  : constant Big := Table_At + Big (Entries.Len) + Width + Big (Pages.Len) + Fill;
      At_Row   : Big;
   begin
      if R_Count /= 1 or else not In_Range (R_First, R_Count, Count (Where, T_Code_Region))
        or else not In_Range (T_First, T_Count, Texts'Length) or else Tail mod Word /= 0 or else Counted > Code_Counted
        or else (Counted /= Code_Counted and then T_Count /= 0) or else Trailer > U32_Last
      then
         S.Ok := False;
         return;
      end if;
      if (Field_Of (Image, T_Code, Code_Slot (F_Unknown12)) and Code_Words_Flag) /= 0 then
         Write (Code_Words, T_Code, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      end if;
      Put_Zeros (Target, S, Width);
      Put_Int (Target, S, Le32, U32 (Trailer));
      Put_Zeros (Target, S, Width - Word);
      if Big (Field_Of (Load (Store, Where, T_Code_Region, R_First), T_Code_Region, Code_Region_Slot (F_Offset))) /= S.Pos - Start
      then
         S.Ok := False;
         return;
      end if;
      Element (Code_Region_Bytes, T_Code_Region, R_First, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      if Table_At /= S.Pos - Start then
         S.Ok := False;
         return;
      end if;
      Put_Span (Target, S, Pool, Entries);
      Put_Zeros (Target, S, Width);
      Put_Span (Target, S, Pool, Pages);
      Put_Zeros (Target, S, Fill);
      if Trailer /= S.Pos - Start then
         S.Ok := False;
         return;
      end if;
      Put_Int (Target, S, Be32, Code_Trailer_Magic);
      At_Row := S.Pos;
      Put_Int (Target, S, Le32, Field_Of (Image, T_Code, Code_Slot (F_Trailer_Unknown4)));
      Mark_Slot (Marks, S, Base, T_Code, Code_Slot (F_Trailer_Unknown4), Row, At_Row);
      Put_Zeros (Target, S, Tail);
      Put_Int (Target, S, Le32, U32 (Trailer));
      Put_Zeros (Target, S, Width - Word);
      if Counted = Code_Counted then
         Code_Texts (T_First, T_Count, Pool, Texts, Base, Target, Marks, S);
      end if;
   end Code_Lists;

   procedure Code
     (Image : Row_Image; Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Start : constant Big := S.Pos;
      Form  : constant U32 := Field_Of (Image, T_Code, Form_Slot);
      Width : constant Big := Width_Of (Field_Of (Image, T_Code, Code_Slot (F_Architecture)));
   begin
      Write (Code_Head, T_Code, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      if Form = Form_Code (Code_Form'Pos (Image_Code)) then
         Rest_Field (Image, T_Code, Code_Slot (F_Image), Row, Pool, Base, Target, Marks, S);
      elsif Form = Form_Code (Code_Form'Pos (Regions_Code)) and then Width > 0 then
         Code_Regions (Image, Row, Start, Width, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      elsif Form = Form_Code (Code_Form'Pos (Lists_Code)) and then Width > 0 then
         Code_Lists (Image, Row, Start, Width, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      else
         S.Ok := False;
      end if;
   end Code;

   procedure Paths
     (Image : Row_Image; Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      T_First     : constant Big := Rows_First (Image, T_Text_Block, Text_Block_Slot (F_Texts));
      T_Count     : constant Big := Rows_Count (Image, T_Text_Block, Text_Block_Slot (F_Texts));
      W_First     : constant Big := Rows_First (Image, T_Text_Block, Text_Block_Slot (F_Words));
      W_Count     : constant Big := Rows_Count (Image, T_Text_Block, Text_Block_Slot (F_Words));
      Writing_0   : constant Boolean := S.Writing;
      Recording_0 : constant Boolean := S.Recording;
      Done        : Big := 0;
      Kind        : U32;
      Count       : Big;
      Size        : Big;
   begin
      if not In_Range (T_First, T_Count, Texts'Length) or else not In_Range (W_First, W_Count, Words'Length)
        or else W_Count mod 2 /= 0
      then
         S.Ok := False;
         return;
      end if;
      Put_Int (Target, S, Be32, U32 (W_Count / 2));
      for P in 0 .. W_Count / 2 - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = Writing_0 and then S.Recording = Recording_0
                                and then Done in 0 .. T_Count);
         exit when not S.Ok;
         Kind := Words (W_First + 2 * P).Value;
         Count := Big (Words (W_First + 2 * P + 1).Value);
         if Kind > U32 (U16'Last) or else Count > Big (U16'Last) or else Count > T_Count - Done then
            S.Ok := False;
         else
            Size := 2 * Half;
            for J in 0 .. Count - 1 loop
               pragma Loop_Invariant (Size in 0 .. 2 * Half + J * U8_Modulus);
               if Texts (T_First + Done + J).Content.Len > U32 (U8'Last) then
                  S.Ok := False;
               else
                  Size := Size + 1 + Big (Texts (T_First + Done + J).Content.Len);
               end if;
            end loop;
            Put_Int (Target, S, Be32, Path_Magic);
            Put_Int (Target, S, Be32, U32 (Size));
            Element (Element_Half, T_Word, W_First + 2 * P, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
            Element (Element_Half, T_Word, W_First + 2 * P + 1, Pool, Words, Texts, Store, Where, Base, Target, Marks,
                     S);
            for J in 0 .. Count - 1 loop
               pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = Writing_0 and then S.Recording = Recording_0);
               Element (Element_Pascal, T_Text, T_First + Done + J, Pool, Words, Texts, Store, Where, Base, Target,
                        Marks, S);
            end loop;
            Done := Done + Count;
         end if;
      end loop;
      if Done /= T_Count then
         S.Ok := False;
      end if;
      Rest_Field (Image, T_Text_Block, Text_Block_Slot (F_Rest), Row, Pool, Base, Target, Marks, S);
   end Paths;

   procedure C_Heap
     (Image : Row_Image; Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Records : Record_Array; Items : Item_Array; Open_Scopes : in out U32_Array; Base : Big;
      Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Records'First = 0
       and then Items'First = 0 and then Open_Scopes'First = 0 and then Target'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Tail        : constant Span := Span_Of (Image, T_C_Heap, C_Heap_Slot (F_Tail));
      Held        : constant Big := Rows_First (Image, T_C_Heap, C_Heap_Slot (F_Records));
      Held_Count  : constant Big := Rows_Count (Image, T_C_Heap, C_Heap_Slot (F_Records));
      First       : constant Big := Rows_First (Image, T_C_Heap, C_Heap_Slot (F_Values));
      N           : constant Big := Rows_Count (Image, T_C_Heap, C_Heap_Slot (F_Values));
      Writing_0   : constant Boolean := S.Writing;
      Recording_0 : constant Boolean := S.Recording;
      Start       : constant Big := S.Pos;
      Len         : Big;
      Ok          : Boolean;
   begin
      Heap_Write.Body_Len (Records, Held, Held_Count, Items, 0, Len, Ok);
      if not Ok or else not In_Range (First, N, Words'Length) or else N > U32_Last or else Len < Word
        or else Len + Big (Tail.Len) + Half * N > U32_Last or else Start > Pos_Cap - Len
      then
         S.Ok := False;
         return;
      end if;
      if S.Writing then
         if not Fits (Target'Length, Start, Len) then
            S.Ok := False;
            return;
         end if;
         Heap_Write.Write_Body
           (Records, Held, Held_Count, Items, Pool, Empty, Empty, False, Open_Scopes, Target, Start, Len, Ok);
         if not Ok then
            S.Ok := False;
            return;
         end if;
      end if;
      Put_Int (Target, S, Be32, U32 (Len + Big (Tail.Len) + Half * N));
      S.Pos := Start + Len;
      Rest_Field (Image, T_C_Heap, C_Heap_Slot (F_Tail), Row, Pool, Base, Target, Marks, S);
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = Writing_0 and then S.Recording = Recording_0);
         exit when not S.Ok;
         if Words (First + K).Value > U32 (U16'Last) then
            S.Ok := False;
         else
            Element (Element_Half, T_Word, First + K, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         end if;
      end loop;
      Put_Int (Target, S, Be32, U32 (Half * N));
   end C_Heap;

   procedure Directory
     (Image : Row_Image; Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      First       : constant Big := Rows_First (Image, T_Directory, Directory_Slot (F_Entries));
      N           : constant Big := Rows_Count (Image, T_Directory, Directory_Slot (F_Entries));
      Writing_0   : constant Boolean := S.Writing;
      Recording_0 : constant Boolean := S.Recording;
   begin
      if not In_Range (First, N, Count (Where, T_Directory_Entry)) or else N > U32_Last then
         S.Ok := False;
         return;
      end if;
      Write (Directory_Head, T_Directory, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      Put_Int (Target, S, Be32, U32 (N));
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = Writing_0 and then S.Recording = Recording_0);
         exit when not S.Ok;
         Element (Element_Directory_Entry, T_Directory_Entry, First + K, Pool, Words, Texts, Store, Where, Base, Target,
                  Marks, S);
         Put_Zeros (Target, S, (Word - S.Pos mod Word) mod Word);
      end loop;
   end Directory;

   procedure Scopes
     (Image : Row_Image; Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      First       : constant Big := Rows_First (Image, T_Number_Block, Number_Block_Slot (F_Records));
      N           : constant Big := Rows_Count (Image, T_Number_Block, Number_Block_Slot (F_Records));
      Rec         : Row_Image;
      Lead        : U32;
      Writing_0   : constant Boolean := S.Writing;
      Recording_0 : constant Boolean := S.Recording;
   begin
      if not In_Range (First, N, Count (Where, T_Number_Record)) then
         S.Ok := False;
         return;
      end if;
      Put_Int (Target, S, Be32, U32 (N));
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = Writing_0 and then S.Recording = Recording_0);
         exit when not S.Ok;
         Rec := Load (Store, Where, T_Number_Record, First + K);
         Lead := Field_Of (Rec, T_Number_Record, Number_Record_Slot (F_Byte));
         if Field_Of (Rec, T_Number_Record, Number_Record_Slot (F_Second)) /= 0 then
            S.Ok := False;
         elsif Lead = Scope_Lead'Pos (Close_Lead) and then Field_Of (Rec, T_Number_Record, Number_Record_Slot (F_Word)) = 0 then
            Element (Element_Scope_Close, T_Number_Record, First + K, Pool, Words, Texts, Store, Where, Base, Target,
                     Marks, S);
         elsif Lead = Scope_Lead'Pos (Item_Lead) or else Lead = Scope_Lead'Pos (Open_Lead) then
            Element (Element_Scope_Word, T_Number_Record, First + K, Pool, Words, Texts, Store, Where, Base, Target,
                     Marks, S);
         else
            S.Ok := False;
         end if;
      end loop;
      Rest_Field (Image, T_Number_Block, Number_Block_Slot (F_Rest), Row, Pool, Base, Target, Marks, S);
   end Scopes;

   procedure Font_Table
     (Image : Row_Image; Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Fonts       : constant Big := Rows_First (Image, T_Font_Table, Font_Table_Slot (F_Fonts));
      N           : constant Big := Rows_Count (Image, T_Font_Table, Font_Table_Slot (F_Fonts));
      Font        : Row_Image;
      Name        : Span;
      Writing_0   : constant Boolean := S.Writing;
      Recording_0 : constant Boolean := S.Recording;
   begin
      Write (Font_Head, T_Font_Table, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      if not In_Range (Fonts, N, Count (Where, T_Font)) then
         S.Ok := False;
         return;
      end if;
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = Writing_0 and then S.Recording = Recording_0);
         exit when not S.Ok;
         Font := Load (Store, Where, T_Font, Fonts + K);
         if Field_Of (Font, T_Font, Font_Slot (F_Name_Offset)) /= 0 then
            Name := Span_Of (Font, T_Font, Font_Slot (F_Name));
            if Name.Len > U32 (U8'Last) then
               S.Ok := False;
            else
               Put (Target, S, U8 (Name.Len));
               Put_Span (Target, S, Pool, Name);
            end if;
         end if;
      end loop;
      Rest_Field (Image, T_Font_Table, Font_Table_Slot (F_Rest), Row, Pool, Base, Target, Marks, S);
   end Font_Table;

   procedure Image_Body
     (Image : Row_Image; Row : Big; Form : U32; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array;
      Store : Byte_Array; Where : Region_Map; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array;
      S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Store'First = 0
       and then Target'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      Ref   : Big;
      Start : Big;
   begin
      if Form = Form_Code (Image_Form'Pos (Header_Form)) then
         Write (Image_Short, T_Image, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         return;
      end if;
      Write (Image_Long, T_Image, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      Write ((if Form = Form_Code (Image_Form'Pos (Padded_Png_Form)) then Image_Padded_Gap else Image_Gap), T_Image, Row, Image,
             Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
      if Form = Form_Code (Image_Form'Pos (Raster_Form)) then
         Rest_Field (Image, T_Image, Image_Slot (F_Pixels), Row, Pool, Base, Target, Marks, S);
      else
         Ref := Big (Field_Of (Image, T_Image, Image_Slot (F_Picture)));
         if Ref not in 0 .. Count (Where, T_Picture) - 1 then
            S.Ok := False;
            return;
         end if;
         Start := S.Pos;
         Picture (Load (Store, Where, T_Picture, Ref), Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         if S.Pos >= Start then
            Mark (Marks, S, Base, T_Picture, Ref, Start, S.Pos - Start);
         end if;
      end if;
      Rest_Field (Image, T_Image, Image_Slot (F_Trailer), Row, Pool, Base, Target, Marks, S);
   end Image_Body;

   function Is_Text_Form (Form : U32) return Boolean is
     (Form <= Text_Form'Pos (Text_Form'Last) and then Form /= Text_Form'Pos (Text_Bookmarks)
      and then Form /= Text_Form'Pos (Text_Paths));

   function Text_Layout (Form : U32) return Layout is
     (case Text_Form'Val (Form) is
        when Text_Pascal => Lw.Declared_Layouts.Text_Pascal,
        when Text_Counted => Lw.Declared_Layouts.Text_Counted,
        when Text_Path => Lw.Declared_Layouts.Text_Path,
        when Text_List => Lw.Declared_Layouts.Text_List,
        when Text_Symbols => Lw.Declared_Layouts.Text_Symbols,
        when Text_Bookmarks | Text_Slots | Text_Paths => Lw.Declared_Layouts.Text_Slots,
        when Text_Counted_List => Lw.Declared_Layouts.Text_Counted_List,
        when Text_Short_List => Lw.Declared_Layouts.Text_Short_List)
   with Pre => Is_Text_Form (Form);

   function Is_Number_Form (Form : U32) return Boolean is
     (Form <= Number_Form'Pos (Number_Form'Last) and then Form /= Number_Form'Pos (Scopes_Form));

   function Number_Layout (Form : U32) return Layout is
     (case Number_Form'Val (Form) is
        when Words_Form => Number_Words,
        when Counted_Form => Number_Counted,
        when Halves_Form => Number_Halves,
        when Little_Counted_Form => Number_Little,
        when Records_Form | Scopes_Form => Number_Records,
        when Zeros_Form => Number_Zeros,
        when Bytes_Form => Number_Bytes,
        when Little_Words_Form => Number_Little_Words)
   with Pre => Is_Number_Form (Form);

   procedure Encode
     (T : Table_Id; Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Types : Type_Array; Deviations : Deviation_Array; Type_Dev : U32_Array; Pools : Pool_Array;
      Records : Record_Array; Items : Item_Array; Open_Scopes : in out U32_Array; Base : Big;
      Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   is
      Writing_0   : constant Boolean := S.Writing;
      Recording_0 : constant Boolean := S.Recording;
      Image : Row_Image;
      Form  : U32;
      Ref   : Big;
      Rest  : Span;
      Start : Big;
   begin
      if T not in Stored or else Row not in 0 .. Count (Where, T) - 1 then
         S.Ok := False;
         return;
      end if;
      Image := Load (Store, Where, T, Row);
      Form := Field_Of (Image, T, Form_Slot);
      case T is
         when T_Text_Block =>
            if not In_Range (Rows_First (Image, T, Text_Block_Slot (F_Texts)), Rows_Count (Image, T, Text_Block_Slot (F_Texts)), Texts'Length)
            then
               S.Ok := False;
            elsif Form = Form_Code (Text_Form'Pos (Text_Paths)) then
               Paths (Image, Row, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
            elsif Form = Form_Code (Text_Form'Pos (Text_Bookmarks)) then
               Bookmarks (Image, Row, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
            elsif Is_Text_Form (Form) then
               Write (Text_Layout (Form), T, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
            else
               S.Ok := False;
            end if;
         when T_Number_Block =>
            if not In_Range (Rows_First (Image, T, Number_Block_Slot (F_Words)), Rows_Count (Image, T, Number_Block_Slot (F_Words)),
                             Words'Length)
            then
               S.Ok := False;
            elsif Form = Form_Code (Number_Form'Pos (Scopes_Form)) then
               Scopes (Image, Row, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
            elsif Is_Number_Form (Form) then
               Write (Number_Layout (Form), T, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
            else
               S.Ok := False;
            end if;
         when T_Digest =>
            Write ((if Form = Form_Code (Digest_Form'Pos (Versioned)) then Digest_Versioned else Digest_Plain), T, Row,
                   Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         when T_Font_Table =>
            Font_Table (Image, Row, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         when T_Type_Ref =>
            if Form = Form_Code (Type_Ref_Form'Pos (Index_Form)) then
               Start := S.Pos;
               Put_Int (Target, S, Be16, Field_Of (Image, T, Type_Ref_Slot (F_Index)));
               Mark_Slot (Marks, S, Base, T, Type_Ref_Slot (F_Index), Row, Start);
            elsif Form = Form_Code (Type_Ref_Form'Pos (Prefixed_Form)) then
               Rest := Span_Of (Image, T, Type_Ref_Slot (F_Rest));
               Put_Int (Target, S, Be16, Rest.Len + Half);
               Start := S.Pos;
               Put_Span (Target, S, Pool, Rest);
               Mark_Slot (Marks, S, Base, T, Type_Ref_Slot (F_Rest), Row, Start);
            elsif Form = Form_Code (Type_Ref_Form'Pos (Pool_Form)) then
               Ref := Big (Field_Of (Image, T, Type_Ref_Slot (F_Pool)));
               if Ref in Pools'Range then
                  Encode_Pool (Types, Words, Texts, Pool, Deviations, Type_Dev, Pools (Ref), Base, Target, Marks, S);
                  S.Writing := Writing_0;
                  S.Recording := Recording_0;
               else
                  S.Ok := False;
               end if;
            else
               S.Ok := False;
            end if;
         when T_Image =>
            Image_Body (Image, Row, Form, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         when T_Picture =>
            Picture (Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
            Rest_Field (Image, T, Picture_Slot (F_Rest), Row, Pool, Base, Target, Marks, S);
         when T_Variant =>
            Variant (Row, Pool, Words, Texts, Store, Where, Types, Deviations, Type_Dev, Pools, Base, Target, Marks, S);
         when T_Tag_Store =>
            Tag_Store
              (Image, Row, Pool, Words, Texts, Store, Where, Types, Deviations, Type_Dev, Pools, Base, Target, Marks, S);
         when T_Metafile =>
            Metafile (Image, Row, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         when T_Version =>
            Write (Version_Record, T, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         when T_Save_Record =>
            Write (Save_Record, T, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
            Form := Field_Of (Image, T, Save_Record_Slot (F_Tail_Form));
            if Form <= Save_Tail'Pos (Save_Tail'Last) then
               Write (Save_Tail_Layout (Save_Tail'Val (Form)), T, Row, Image, Pool, Words, Texts, Store, Where, Base,
                      Target, Marks, S);
            else
               S.Ok := False;
            end if;
         when T_History =>
            Write (History, T, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         when T_Icon =>
            Write (Icon_Image, T, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         when T_Code =>
            Code (Image, Row, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         when T_Print =>
            Write (Print, T, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         when T_Text_Record =>
            Write (Text_Record, T, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         when T_C_Heap =>
            C_Heap (Image, Row, Pool, Words, Texts, Store, Where, Records, Items, Open_Scopes, Base, Target, Marks, S);
         when T_Directory =>
            Directory (Image, Row, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         when others =>
            S.Ok := False;
      end case;
   end Encode;

end Lw.Declared_Encode;
