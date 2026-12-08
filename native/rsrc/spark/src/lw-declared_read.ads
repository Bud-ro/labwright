with Lw.Rows;              use Lw.Rows;
with Lw.Store;             use Lw.Store;
with Lw.Types;             use Lw.Types;
with Lw.Declared_Layouts;  use Lw.Declared_Layouts;

package Lw.Declared_Read with
  Pure,
  Always_Terminates
is

   type Reader is record
      Lo     : Big;
      Len    : Big;
      At_Pos : Big;
      Ok     : Boolean;
      Room   : Boolean;
   end record;

   function Valid (Pool : Byte_Array; R : Reader) return Boolean is
     (Pool'First = 0 and then Pool'Length <= U32_Last and then Fits (Pool'Length, R.Lo, R.Len)
       and then R.At_Pos in 0 .. R.Len);

   function Left (R : Reader) return Big is (R.Len - R.At_Pos) with
     Pre => R.At_Pos in 0 .. R.Len;

   type Fill is record
      Words : Length;
      Texts : Length;
   end record;

   function Fits_Out (Words : Word_Array; Texts : Text_Array; F : Fill) return Boolean is
     (Words'First = 0 and then Texts'First = 0 and then F.Words <= Words'Length and then F.Texts <= Texts'Length);

   procedure Get_Int (Pool : Byte_Array; R : in out Reader; C : Coding; Value : out U32) with
     Pre  => Valid (Pool, R),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room;

   procedure Take (R : in out Reader; N : Big; S : out Span) with
     Pre  => R.At_Pos in 0 .. R.Len and then R.Lo in 0 .. U32_Last and then R.Lo + R.Len <= U32_Last,
     Post => R.At_Pos in 0 .. R.Len and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room;

   procedure Skip (R : in out Reader; N : Big) with
     Pre  => R.At_Pos in 0 .. R.Len,
     Post => R.At_Pos in 0 .. R.Len and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room;

   procedure Expect (Pool : Byte_Array; R : in out Reader; Value : U32; C : Coding) with
     Pre  => Valid (Pool, R),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room;

   procedure Skip_Zeros (Pool : Byte_Array; R : in out Reader; N : Big) with
     Pre  => Valid (Pool, R),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room;

   procedure Read
     (L      : Layout;
      T      : Table_Id;
      Pool   : Byte_Array;
      R      : in out Reader;
      Image  : in out Row_Image;
      Words  : in out Word_Array;
      Texts  : in out Text_Array;
      Store  : in out Byte_Array;
      Where  : in out Region_Map;
      F      : in out Fill)
   with
     Pre  => Valid (Pool, R) and then Fits_Out (Words, Texts, F),
     Post => Valid (Pool, R) and then Fits_Out (Words, Texts, F)
       and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len;

   procedure Add
     (Child : Table_Id;
      Elem  : Row_Image;
      Words : in out Word_Array;
      Texts : in out Text_Array;
      Store : in out Byte_Array;
      Where : in out Region_Map;
      F     : in out Fill;
      R     : in out Reader)
   with
     Pre  => Fits_Out (Words, Texts, F),
     Post => Fits_Out (Words, Texts, F)
       and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.At_Pos = R'Old.At_Pos
       and then F.Words >= F'Old.Words and then F.Texts >= F'Old.Texts;

   function Signature_At (Pool : Byte_Array; Lo : Big; Len : Big; At_Offset : Big; Lead : U32; Tail : U32) return Boolean
   with Pre => Pool'First = 0 and then Fits (Pool'Length, Lo, Len) and then At_Offset >= 0;

   function Rows_Of (Child : Table_Id; Where : Region_Map; F : Fill) return Length is
     (case Child is
        when T_Word => F.Words,
        when T_Text => F.Texts,
        when Stored => Count (Where, Child),
        when others => 0);

end Lw.Declared_Read;
