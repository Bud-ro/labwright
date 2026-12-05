with Lw.Rows; use Lw.Rows;

package Lw.Declared_Layouts with
  Pure,
  Always_Terminates
is

   type Coding is (Byte, Be16, Be32, Le16, Le32);

   Width : constant array (Coding) of Big := [Byte => 1, Be16 | Le16 => 2, Be32 | Le32 => 4];

   function Little (C : Coding) return Boolean is (C in Le16 | Le32);

   type Kind is (Int, Fixed_Bytes, Rest, Pascal, Counted, Magic, Zeros, Slack, Again, Tail_Length, Group);

   type Counter is (Prefix, Fixed, Fit, Until_End);

   type Element_Kind is (No_Element, Pascal_Text, Counted_Text, Word32, Half_Word, Little_Half, Font);

   Path_Magic : constant U32 := 16#5054_4830#;
   Code_Magic : constant U32 := 16#636f_6465#;
   Emf_Magic  : constant U32 := 16#2045_4d46#;

   Slot_Len   : constant := 256;
   Digest_Len : constant := 16;
   Cout_Words : constant := 2;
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
   end record;

   type Field_List is array (Positive range <>) of Field;

   Max_Fields : constant := 25;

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
   function Units (Slot : Natural; Len : Measure) return Field is ((K => Rest, Slot => Slot, Len => Len, others => <>));
   function Pascal_Of (Slot : Natural) return Field is ((K => Pascal, Slot => Slot, others => <>));
   function Counted_Of (Slot : Natural) return Field is ((K => Counted, Slot => Slot, others => <>));
   function Magic_Of (M : U32) return Field is ((K => Magic, Magic => M, others => <>));
   function Zeros_Of (Len : Measure) return Field is ((K => Zeros, Len => Len, others => <>));
   function Slack_Of (Slot : Natural) return Field is ((K => Slack, Slot => Slot, others => <>));
   function Again_Of (C : Coding; Slot : Natural) return Field is ((K => Again, C => C, Slot => Slot, others => <>));
   function Tail_Of (C : Coding) return Field is ((K => Tail_Length, C => C, others => <>));
   function Many
     (Child : Table_Id; Slot : Natural; Count : Counter; Each : Element_Kind; C : Coding := Be32; Per : Measure := 1;
      Stride : Measure := 0; Len : Measure := 0) return Field
   is ((K => Group, C => C, Slot => Slot, Len => Len, Child => Child, Count => Count, Per => Per, Stride => Stride,
        Of_Each => Each, Magic => 0));

   type Layout is
     (Text_Pascal, Text_Counted, Text_Path, Text_List, Text_Symbols, Text_Slots, Number_Words, Number_Cout,
      Number_Counted, Number_Halves, Number_Little, Number_Count, Digest_Plain, Digest_Versioned, Version_Record,
      Save_Record, History, Font_Head, Icon_Image, Image_Short, Image_Long, Png_Head, Mng_Head, Code_Head, Print,
      Metafile_Head, Text_Record, Element_Pascal, Element_Counted, Element_Word, Element_Half, Element_Little,
      Element_Font, Tail_Rest);

   function Of_Element (E : Element_Kind) return Layout is
     (case E is
        when No_Element | Word32 => Element_Word,
        when Pascal_Text => Element_Pascal,
        when Counted_Text => Element_Counted,
        when Half_Word => Element_Half,
        when Little_Half => Element_Little,
        when Font => Element_Font);

   Value_Slot : constant := 0;

   Section_Slot      : constant := 0;
   Form_Slot         : constant := 1;
   Block_Value_Slot  : constant := 2;
   Block_Texts_Slot  : constant := 4;
   Block_Words_Slot  : constant := 5;
   Block_Rest_Slot   : constant := 7;
   Number_Words_Slot : constant := 3;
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
   Image_Gap_Slot    : constant := 9;
   Image_Pixels_Slot : constant := 10;
   Image_Trailer_Slot : constant := 11;
   Chunks_Slot       : constant := 15;
   Picture_Rest_Slot : constant := 16;
   Chunk_Type_Slot   : constant := 0;
   Chunk_Data_Slot   : constant := 1;
   Tag_Framing_Slot  : constant := 2;
   Tag_Objects_Slot  : constant := 3;
   Tag_Entries_Slot  : constant := 4;
   Tag_Rest_Slot     : constant := 5;
   Entry_Name_Slot   : constant := 0;
   Entry_Value_Slot  : constant := 1;
   Header_Rest_Slot  : constant := 21;
   Records_Slot      : constant := 22;
   Metafile_Rest_Slot : constant := 23;
   Record_Type_Slot  : constant := 0;
   Record_Data_Slot  : constant := 1;

   function Fields (L : Layout) return Description is
     (case L is
        when Text_Pascal => Pack ([Pascal_Of (3), Rest_Of (7)]),
        when Text_Counted => Pack ([Counted_Of (3), Slack_Of (6), Rest_Of (7)]),
        when Text_Path => Pack ([Magic_Of (Path_Magic), Tail_Of (Be32), Int (Be16, 2), Many (T_Text, 4, Prefix, Pascal_Text, Be16),
           Rest_Of (7)]),
        when Text_List => Pack ([Many (T_Text, 4, Prefix, Pascal_Text), Rest_Of (7)]),
        when Text_Symbols => Pack ([Many (T_Text, 4, Prefix, Counted_Text, Per => Pair), Rest_Of (7)]),
        when Text_Slots => Pack ([Many (T_Text, 4, Prefix, Pascal_Text, Stride => Slot_Len), Rest_Of (7)]),
        when Number_Words => Pack ([Many (T_Word, 3, Fit, Word32), Rest_Of (4)]),
        when Number_Cout => Pack ([Many (T_Word, 3, Fixed, Word32, Len => Cout_Words), Rest_Of (4)]),
        when Number_Counted => Pack ([Many (T_Word, 3, Prefix, Word32), Rest_Of (4)]),
        when Number_Halves => Pack ([Many (T_Word, 3, Until_End, Half_Word), Rest_Of (4)]),
        when Number_Little => Pack ([Many (T_Word, 3, Prefix, Little_Half, Le16), Rest_Of (4)]),
        when Number_Count => Pack ([Int (Be32, 2), Rest_Of (4)]),
        when Digest_Plain => Pack ([Units (3, Digest_Len)]),
        when Digest_Versioned => Pack ([Int (Le32, 2), Units (3, Digest_Len)]),
        when Version_Record => Pack ([Int (Be32, 1), Int (Be16, 2), Pascal_Of (4), Pascal_Of (5), Rest_Of (6)]),
        when Save_Record => Pack ([Int (Be32, 1), Int (Be32, 2), Int (Be32, 3), Int (Be32, 4), Int (Be16, 10), Int (Be16, 11), Int (Be16, 12),
           Int (Be16, 13), Int (Be32, 5), Int (Be32, 6), Int (Be16, 14), Int (Be16, 15), Int (Be32, 7),
           Span_Of (18, 12), Span_Of (19, 16), Int (Be32, 8), Int (Be32, 9), Int (Be16, 16), Int (Be16, 17),
           Span_Of (20, 16), Rest_Of (21)]),
        when History => Pack ([Int (Be32, 1), Int (Be32, 2), Int (Be32, 3), Int (Be32, 4), Span_Of (11, 4), Int (Be16, 7), Int (Be16, 8),
           Int (Be16, 9), Int (Be16, 10), Int (Be32, 5), Int (Be32, 6), Span_Of (12, 4)]),
        when Font_Head => Pack ([Int (Be16, 1), Int (Be16, 2), Int (Be16, 3), Many (T_Font, 5, Prefix, Font, Be16)]),
        when Icon_Image => Pack ([Rest_Of (2)]),
        when Image_Short => Pack ([Zeros_Of (4), Int (Be16, 2), Int (Be16, 3), Int (Be16, 4), Span_Of (8, 6)]),
        when Image_Long => Pack ([Zeros_Of (4), Int (Be16, 2), Int (Be16, 3), Int (Be16, 4), Span_Of (8, 12), Int (Be32, 6), Zeros_Of (4),
           Again_Of (Be16, 2), Again_Of (Be16, 3), Again_Of (Be16, 4), Zeros_Of (4)]),
        when Png_Head => Pack ([Int (Be32, 2), Int (Be32, 3), Int (Byte, 9), Int (Byte, 10), Int (Byte, 11), Int (Byte, 12),
           Int (Byte, 13)]),
        when Mng_Head => Pack ([Int (Be32, 2), Int (Be32, 3), Int (Be32, 4), Int (Be32, 5), Int (Be32, 6), Int (Be32, 7), Int (Be32, 8)]),
        when Code_Head => Pack ([Int (Le32, 1), Int (Be32, 2), Int (Le32, 3), Int (Le32, 4), Int (Le32, 5), Magic_Of (Code_Magic),
           Rest_Of (6)]),
        when Print => Pack ([Int (Le32, 1), Int (Le32, 2), Span_Of (17, 8), Int (Le32, 3), Int (Le16, 11), Int (Le16, 12),
           Int (Le32, 4), Int (Le16, 13), Int (Le16, 14), Int (Le32, 5), Span_Of (18, 4), Span_Of (19, 8),
           Span_Of (20, 28), Span_Of (21, 16), Int (Le32, 6), Int (Le32, 7), Int (Le32, 8), Int (Le32, 9),
           Span_Of (22, 4), Int (Le16, 15), Int (Le16, 16), Int (Le32, 10), Span_Of (23, 8),
           Many (T_Word, 24, Until_End, Word32)]),
        when Metafile_Head => Pack ([Int (Le32, 1), Int (Le32, 2), Int (Le32, 3), Int (Le32, 4), Int (Le32, 5), Int (Le32, 6), Int (Le32, 7),
           Int (Le32, 8), Magic_Of (Emf_Magic), Int (Le32, 9), Int (Le32, 10), Int (Le32, 11), Int (Le16, 12),
           Zeros_Of (2), Int (Le32, 14), Int (Le32, 15), Int (Le32, 16), Int (Le32, 17), Int (Le32, 18),
           Int (Le32, 19), Int (Le32, 20)]),
        when Text_Record => Pack ([Span_Of (8, 8), Int (Be32, 1), Int (Be16, 4), Int (Be16, 5), Int (Be16, 6), Int (Be16, 7),
           Span_Of (9, 16), Int (Be32, 3), Int (Be32, 2), Span_Of (10, 28), Many (T_Text, 11, Until_End, Counted_Text)]),
        when Element_Pascal => Pack ([Pascal_Of (Value_Slot)]),
        when Element_Counted => Pack ([Counted_Of (Value_Slot)]),
        when Element_Word => Pack ([Int (Be32, Value_Slot)]),
        when Element_Half => Pack ([Int (Be16, Value_Slot)]),
        when Element_Little => Pack ([Int (Le16, Value_Slot)]),
        when Element_Font => Pack ([Int (Be32, 0), Int (Be16, 1), Int (Byte, 2), Int (Byte, 3), Int (Be16, 4), Int (Be16, 5), Int (Be16, 6),
           Int (Be16, 7)]),
        when Tail_Rest => Pack ([]));

end Lw.Declared_Layouts;
