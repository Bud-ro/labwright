with Lw.Rows;       use Lw.Rows;
with Lw.Row_Places; use Lw.Row_Places;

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
   Directory_Magic    : constant U32 := 16#6164_6972#;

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
     (Text_Pascal, Text_Counted, Text_Path, Text_List, Text_Symbols, Text_Slots, Text_Counted_List, Text_Short_List,
      Number_Words, Number_Cout,
      Number_Counted, Number_Halves, Number_Little, Number_Records, Number_Zeros, Number_Bytes, Number_Little_Words,
      Digest_Plain, Digest_Versioned, Version_Record,
      Save_Record, Save_Words, Save_Guid, Save_Guid_Byte, Save_Guid_Words, Save_Digest, Save_Other, History, Font_Head, Icon_Image, Image_Short, Image_Long, Image_Gap, Image_Padded_Gap, Png_Head,
      Mng_Head, Code_Head, Code_Words, Code_Region_Bytes, Code_Import_Head, Code_Fixup, Print, Metafile_Head, Text_Record, Element_Pascal, Element_Counted, Element_Word,
      Element_Half, Element_Little, Element_Font, Element_Record, Element_Scope_Word, Element_Scope_Close, Element_Byte,
      Element_Little_Word, Directory_Head, Element_Directory_Entry, Tail_Rest);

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

   Section_Slot : constant := Text_Block_Field'Pos (F_Section);
   Form_Slot    : constant := Text_Block_Field'Pos (F_Form);
   Image_Zero10      : constant := 2;

   function Marks_Fields (T : Table_Id) return Boolean is (T not in T_Text | T_Word | T_Picture | T_Picture_Chunk | T_Tag_Entry);

   function Marks_Field (F : Field) return Boolean is
     (F.Marked and then F.K in Int | Fixed_Bytes | Optional_Bytes | Rest | Pascal | Counted);

   function Fields (L : Layout) return Description;

end Lw.Declared_Layouts;
