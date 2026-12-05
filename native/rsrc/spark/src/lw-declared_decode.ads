with Lw.Rows;             use Lw.Rows;
with Lw.Store;            use Lw.Store;
with Lw.Types;            use Lw.Types;
with Lw.Declared_Read;    use Lw.Declared_Read;

package Lw.Declared_Decode with
  Always_Terminates
is

   type Outcome is (Unknown_Tag, Decoded, Faulted, Needs_Pool, No_Room);

   type Version_Context is record
      Known : Boolean;
      Value : U32;
   end record;

   type Text_Form is (Text_Pascal, Text_Counted, Text_Path, Text_List, Text_Symbols, Text_Bookmarks, Text_Slots);
   type Number_Form is (Words_Form, Counted_Form, Halves_Form, Little_Counted_Form, Count_Form);
   type Digest_Form is (Plain, Versioned);
   type Type_Ref_Form is (Index_Form, Pool_Form, Prefixed_Form);
   type Image_Form is (Header_Form, Png_Form, Padded_Png_Form, Raster_Form);
   type Picture_Form is (Png, Mng);
   type Tag_Store_Form is (Vi_Tags, Diagram_Tags);
   type Framing is (Bare, Length_Framed, Self_Length);

   function Form_Code (Pos : Natural) return U32 is (U32 (Pos));

   procedure Set_Field (Image : in out Row_Image; T : Table_Id; Slot : Natural; Value : U32);

   procedure Decode
     (Tag     : U32;
      Pool    : Bytes;
      Lo      : Big;
      Len     : Big;
      Section : U32;
      Version : Version_Context;
      Words   : in out Word_Table;
      Texts   : in out Text_Table;
      Store   : in out Bytes;
      Where   : in out Lw.Words;
      F       : in out Fill;
      Head    : out Table_Id;
      Row     : out Big;
      Result  : out Outcome;
      Inline  : out Boolean)
   with
     Pre  => Pool'Length <= U32_Last and then Fits (Pool'Length, Lo, Len)
       and then Fits_Out (Words, Texts, Store, Where, F),
     Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where);

end Lw.Declared_Decode;
