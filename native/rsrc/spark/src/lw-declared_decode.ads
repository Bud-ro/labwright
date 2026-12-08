with Lw.Rows;             use Lw.Rows;
with Lw.Store;            use Lw.Store;
with Lw.Types;            use Lw.Types;
with Lw.Declared_Read;    use Lw.Declared_Read;
with Lw.Declared_Layouts; use Lw.Declared_Layouts;

package Lw.Declared_Decode with
  Always_Terminates
is

   type Outcome is (Unknown_Tag, Decoded, Faulted, Needs_Pool, Needs_Walk, Needs_Variant, No_Room);

   type Version_Context is record
      Known : Boolean;
      Value : U32;
   end record;

   type Text_Form is
     (Text_Pascal, Text_Counted, Text_Path, Text_List, Text_Symbols, Text_Bookmarks, Text_Slots, Text_Paths,
      Text_Counted_List, Text_Short_List);
   type Number_Form is
     (Words_Form, Counted_Form, Halves_Form, Little_Counted_Form, Records_Form, Scopes_Form, Zeros_Form, Bytes_Form,
      Little_Words_Form);
   type Scope_Lead is (No_Lead, Item_Lead, Open_Lead, Close_Lead);
   type Digest_Form is (Plain, Versioned);
   type Type_Ref_Form is (Index_Form, Pool_Form, Prefixed_Form);
   type Image_Form is (Header_Form, Png_Form, Padded_Png_Form, Raster_Form);
   type Picture_Form is (Png, Mng);
   type Tag_Store_Form is (Vi_Tags, Diagram_Tags);
   type Framing is (Bare, Length_Framed, Self_Length);
   type Code_Form is (Image_Code, Regions_Code, Lists_Code);
   type Save_Tail is (No_Tail, Words_Tail, Guid_Tail, Guid_Byte_Tail, Guid_Words_Tail, Digest_Tail, Other_Tail);

   function Save_Tail_Layout (T : Save_Tail) return Layout is
     (case T is
        when No_Tail => Tail_Rest,
        when Words_Tail => Save_Words,
        when Guid_Tail => Save_Guid,
        when Guid_Byte_Tail => Save_Guid_Byte,
        when Guid_Words_Tail => Save_Guid_Words,
        when Digest_Tail => Save_Digest,
        when Other_Tail => Save_Other);

   function Tag_Framing (Version : U32) return Framing;

   function Form_Code (Pos : Natural) return U32 is (U32 (Pos));

   procedure Set_Field (Image : in out Row_Image; T : Table_Id; Slot : Natural; Value : U32) with
     Global => null;

   procedure Set_Span_Field (Image : in out Row_Image; T : Table_Id; Slot : Natural; Value : Span) with
     Global => null;

   procedure Set_Rows (Image : in out Row_Image; T : Table_Id; Slot : Natural; First : Big; Count : Big) with
     Global => null;

   function Blank_Of (T : Table_Id; Section : U32; Form : U32) return Row_Image with
     Global => null;

   procedure Push
     (Store  : in out Byte_Array;
      Where  : in out Region_Map;
      T      : Stored;
      Image  : Row_Image;
      Row    : out Big;
      Result : out Outcome)
   with
     Post => Row in 0 .. U32_Last;

   procedure Decode
     (Tag     : U32;
      Pool    : Byte_Array;
      Lo      : Big;
      Len     : Big;
      Section : U32;
      Version : Version_Context;
      Words   : in out Word_Array;
      Texts   : in out Text_Array;
      Store   : in out Byte_Array;
      Where   : in out Region_Map;
      F       : in out Fill;
      Head    : out Table_Id;
      Row     : out Big;
      Result  : out Outcome;
      Inline  : out Boolean)
   with
     Pre  => Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F);

end Lw.Declared_Decode;
