with Lw.Rows; use Lw.Rows;

package Lw.Declared_Layouts with
  Pure,
  Always_Terminates
is

   type Coding is (Byte, Be16, Be32, Le16, Le32);

   Width : constant array (Coding) of Big := [Byte => 1, Be16 | Le16 => 2, Be32 | Le32 => 4];

   function Little (C : Coding) return Boolean is (C in Le16 | Le32);

   type Kind is
     (Int, Fixed_Bytes, Optional_Bytes, Rest, Pascal, Counted, Magic, Zeros, Slack, Again, Tail_Length, Group);

   type Counter is (Prefix, Fixed, Fit, Until_End);

   type Element_Kind is
     (No_Element, Pascal_Text, Counted_Text, Word32, Half_Word, Little_Half, Font, Number_Triple, Byte_Word, Little_Word);

   Path_Magic : constant U32 := 16#5054_4830#;
   Code_Magic : constant U32 := 16#636f_6465#;
   Emf_Magic  : constant U32 := 16#2045_4d46#;
   Code_Trailer_Magic : constant U32 := 16#434f_4445#;
   Code_Table_Mark    : constant U32 := 16#bade_ebad#;
   Code_Words_Flag    : constant U32 := 16#100#;
   Code_List_Close    : constant U32 := 1;
   Code_Counted       : constant U32 := 1;

   type Code_Architecture is (I386, M386, Wx64, Mx64, Am64);

   Architecture_Code : constant array (Code_Architecture) of U32 :=
     [I386 => 16#6933_3836#, M386 => 16#6d33_3836#, Wx64 => 16#7778_3634#, Mx64 => 16#6d78_3634#, Am64 => 16#414d_3634#];

   Address_Width : constant array (Code_Architecture) of Big := [I386 | M386 => 4, Wx64 | Mx64 | Am64 => 8];

   function Width_Of (Architecture : U32) return Big is
     (if Architecture = Architecture_Code (I386) then Address_Width (I386)
      elsif Architecture = Architecture_Code (M386) then Address_Width (M386)
      elsif Architecture = Architecture_Code (Wx64) then Address_Width (Wx64)
      elsif Architecture = Architecture_Code (Mx64) then Address_Width (Mx64)
      elsif Architecture = Architecture_Code (Am64) then Address_Width (Am64)
      else 0);

   Slot_Len   : constant := 256;
   Digest_Len : constant := 16;
   Cout_Words : constant := 2;
   Print_Zeros_48  : constant := 28;
   Print_Zeros_120 : constant := 8;
   Pair       : constant := 2;

   subtype Measure is Big range 0 .. U32_Last;

   type Field is record
      K       : Kind;
      C       : Coding := Be32;
      Slot    : Natural := 0;
      Len     : Measure := 0;
      Magic   : U32 := 0;
      Child   : Table_Id := T_Word;
      Count   : Counter := Prefix;
      Per     : Measure := 1;
      Stride  : Measure := 0;
      Of_Each : Element_Kind := No_Element;
      Marked  : Boolean := True;
   end record;

   type Field_List is array (Positive range <>) of Field;

   Max_Fields : constant := 30;

   subtype Field_Count is Natural range 0 .. Max_Fields;

   type Field_Array is array (Positive range 1 .. Max_Fields) of Field;

   type Description is record
      Count : Field_Count;
      Items : Field_Array;
   end record;

   function Pack (L : Field_List) return Description with
     Pre => L'Length <= Max_Fields and then L'First = 1;

   function Int (C : Coding; Slot : Natural) return Field is ((K => Int, C => C, Slot => Slot, others => <>));
   function Span_Of (Slot : Natural; Len : Measure) return Field is ((K => Fixed_Bytes, Slot => Slot, Len => Len, others => <>));
   function Rest_Of (Slot : Natural) return Field is ((K => Rest, Slot => Slot, others => <>));
   function Maybe_Of (Slot : Natural; Len : Measure) return Field is
     ((K => Optional_Bytes, Slot => Slot, Len => Len, others => <>));
   function Pascal_Of (Slot : Natural) return Field is ((K => Pascal, Slot => Slot, others => <>));
   function Counted_Of (Slot : Natural) return Field is ((K => Counted, Slot => Slot, others => <>));
   function Magic_Of (M : U32) return Field is ((K => Magic, Magic => M, others => <>));
   function Zeros_Of (Len : Measure) return Field is ((K => Zeros, Len => Len, others => <>));
   function Slack_Of (Slot : Natural) return Field is ((K => Slack, Slot => Slot, others => <>));
   function Again_Of (C : Coding; Slot : Natural) return Field is ((K => Again, C => C, Slot => Slot, others => <>));
   function Tail_Of (C : Coding) return Field is ((K => Tail_Length, C => C, others => <>));
   function Unmarked (F : Field) return Field is ((F with delta Marked => False));
   function Many
     (Child : Table_Id; Slot : Natural; Count : Counter; Each : Element_Kind; C : Coding := Be32; Per : Measure := 1;
      Stride : Measure := 0; Len : Measure := 0) return Field
   is ((K => Group, C => C, Slot => Slot, Len => Len, Child => Child, Count => Count, Per => Per, Stride => Stride,
        Of_Each => Each, Magic => 0, Marked => True));

   type Layout is
     (Text_Pascal, Text_Counted, Text_Path, Text_List, Text_Symbols, Text_Slots, Text_Counted_List, Number_Words, Number_Cout,
      Number_Counted, Number_Halves, Number_Little, Number_Records, Number_Zeros, Number_Bytes, Number_Little_Words,
      Digest_Plain, Digest_Versioned, Version_Record,
      Save_Record, Save_Words, Save_Guid, Save_Guid_Byte, Save_Guid_Words, Save_Digest, Save_Other, History, Font_Head, Icon_Image, Image_Short, Image_Long, Image_Gap, Image_Padded_Gap, Png_Head,
      Mng_Head, Code_Head, Code_Words, Code_Region_Bytes, Code_Import_Head, Code_Fixup, Print, Metafile_Head, Text_Record, Element_Pascal, Element_Counted, Element_Word,
      Element_Half, Element_Little, Element_Font, Element_Record, Element_Scope_Word, Element_Scope_Close, Element_Byte,
      Element_Little_Word, Tail_Rest);

   function Of_Element (E : Element_Kind) return Layout is
     (case E is
        when No_Element | Word32 => Element_Word,
        when Pascal_Text => Element_Pascal,
        when Counted_Text => Element_Counted,
        when Half_Word => Element_Half,
        when Little_Half => Element_Little,
        when Font => Element_Font,
        when Number_Triple => Element_Record,
        when Byte_Word => Element_Byte,
        when Little_Word => Element_Little_Word);

   Value_Slot : constant := 0;

   Section_Slot      : constant := 0;
   Form_Slot         : constant := 1;
   Block_Value_Slot  : constant := 2;
   Block_Texts_Slot  : constant := 4;
   Block_Words_Slot  : constant := 5;
   Block_Rest_Slot   : constant := 7;
   Number_Words_Slot : constant := 3;
   Number_Records_Slot : constant := 4;
   Number_Rest_Slot  : constant := 5;
   Number_Word_Slot  : constant := 0;
   Number_Second_Slot : constant := 1;
   Number_Byte_Slot  : constant := 2;
   Font_Name_Slot    : constant := 8;
   Font_Offset_Slot  : constant := 0;
   Fonts_Slot        : constant := 5;
   Font_Rest_Slot    : constant := 6;
   Ref_Index_Slot    : constant := 2;
   Ref_Pool_Slot     : constant := 3;
   Ref_Rest_Slot     : constant := 4;
   Icon_Bits_Slot    : constant := 1;
   Image_Width_Slot  : constant := 2;
   Image_Height_Slot : constant := 3;
   Image_Depth_Slot  : constant := 4;
   Image_Bytes_Slot  : constant := 6;
   Image_Picture_Slot : constant := 7;
   Image_Pixels_Slot : constant := 14;
   Image_Trailer_Slot : constant := 15;
   Image_Zero10      : constant := 2;
   Chunks_Slot       : constant := 15;
   Picture_Rest_Slot : constant := 16;
   Chunk_Type_Slot   : constant := 0;
   Chunk_Data_Slot   : constant := 1;
   Tag_Framing_Slot  : constant := 2;
   Tag_Objects_Slot  : constant := 3;
   Tag_Entries_Slot  : constant := 4;
   Tag_Rest_Slot     : constant := 5;
   Entry_Name_Slot   : constant := 0;
   Entry_Variant_Slot : constant := 1;
   Entry_Value_Slot  : constant := 2;
   Variant_Version_Slot : constant := 1;
   Variant_Pool_Slot : constant := 2;
   Variant_Name_Slot : constant := 3;
   Variant_Data_Slot : constant := 4;
   Variant_Classed_Slot : constant := 5;
   Variant_Edits_Slot : constant := 6;
   Variant_Attributes_Slot : constant := 7;
   Header_Rest_Slot  : constant := 21;
   Records_Slot      : constant := 22;
   Metafile_Rest_Slot : constant := 23;
   Record_Type_Slot  : constant := 0;
   Record_Data_Slot  : constant := 1;
   Record_Words_Slot : constant := 2;
   Record_Info_Slot  : constant := 3;
   Record_Bits_Slot  : constant := 4;
   Code_Architecture_Slot : constant := 2;
   Code_Table_Slot   : constant := 4;
   Code_Unknown12_Slot : constant := 5;
   Code_Fill_Slot    : constant := 9;
   Code_Trailer_Slot : constant := 10;
   Code_Trailer_Fill_Slot : constant := 11;
   Code_Counted_Slot : constant := 12;
   Code_Regions_Slot : constant := 13;
   Code_Imports_Slot : constant := 14;
   Code_Texts_Slot   : constant := 15;
   Code_Entries_Slot : constant := 16;
   Code_Pages_Slot   : constant := 17;
   Code_Image_Slot   : constant := 18;
   Save_Digest96_Slot : constant := 23;
   Save_Tail_Slot    : constant := 24;
   Region_Offset_Slot : constant := 0;
   Region_Bytes_Slot : constant := 1;
   Region_Fixups_Slot : constant := 2;
   Import_Fixups_Slot : constant := 2;

   function Marks_Fields (T : Table_Id) return Boolean is (T not in T_Text | T_Word | T_Picture | T_Picture_Chunk | T_Tag_Entry);

   function Marks_Field (F : Field) return Boolean is
     (F.Marked and then F.K in Int | Fixed_Bytes | Optional_Bytes | Rest | Pascal | Counted);

   function Fields (L : Layout) return Description;

end Lw.Declared_Layouts;
