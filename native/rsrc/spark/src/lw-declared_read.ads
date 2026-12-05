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

   function Valid (Pool : Bytes; R : Reader) return Boolean is
     (Pool'Length <= U32_Last and then Fits (Pool'Length, R.Lo, R.Len) and then R.At_Pos in 0 .. R.Len);

   function Left (R : Reader) return Big is (R.Len - R.At_Pos) with
     Pre => R.At_Pos in 0 .. R.Len;

   type Fill is record
      Words : Length;
      Texts : Length;
   end record;

   function Fits_Out (Words : Word_Table; Texts : Text_Table; Store : Bytes; Where : Lw.Words; F : Fill) return Boolean is
     (F.Words <= Words'Length and then F.Texts <= Texts'Length and then Laid_Out (Store'Length, Where));

   function Kept_Out (Before : Lw.Words; After : Lw.Words) return Boolean is (Same_Regions (Before, After)) with
     Ghost;

   procedure Get_Int (Pool : Bytes; R : in out Reader; C : Coding; Value : out U32) with
     Pre  => Valid (Pool, R),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room;

   procedure Take (R : in out Reader; N : Big; S : out Span) with
     Pre  => R.At_Pos in 0 .. R.Len and then R.Lo in 0 .. U32_Last and then R.Lo + R.Len <= U32_Last,
     Post => R.At_Pos in 0 .. R.Len and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room;

   procedure Expect (Pool : Bytes; R : in out Reader; Value : U32; C : Coding) with
     Pre  => Valid (Pool, R),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room;

   procedure Skip_Zeros (Pool : Bytes; R : in out Reader; N : Big) with
     Pre  => Valid (Pool, R),
     Post => Valid (Pool, R) and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.Room = R'Old.Room;

   procedure Read
     (L      : Layout;
      T      : Table_Id;
      Pool   : Bytes;
      R      : in out Reader;
      Image  : in out Row_Image;
      Words  : in out Word_Table;
      Texts  : in out Text_Table;
      Store  : in out Bytes;
      Where  : in out Lw.Words;
      F      : in out Fill)
   with
     Pre  => Valid (Pool, R) and then Fits_Out (Words, Texts, Store, Where, F),
     Post => Valid (Pool, R) and then Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
       and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len;

   procedure Add
     (Child : Table_Id;
      Elem  : Row_Image;
      Words : in out Word_Table;
      Texts : in out Text_Table;
      Store : in out Bytes;
      Where : in out Lw.Words;
      F     : in out Fill;
      R     : in out Reader)
   with
     Pre  => Fits_Out (Words, Texts, Store, Where, F),
     Post => Fits_Out (Words, Texts, Store, Where, F) and then Same_Regions (Where'Old, Where)
       and then R.Lo = R'Old.Lo and then R.Len = R'Old.Len and then R.At_Pos = R'Old.At_Pos;

   function Rows_Of (Child : Table_Id; Where : Lw.Words; F : Fill) return Big is
     (case Child is
        when T_Word => F.Words,
        when T_Text => F.Texts,
        when Stored => Count (Where, Child),
        when others => 0)
   with Pre => Where'Length >= Where_Len;

end Lw.Declared_Read;
