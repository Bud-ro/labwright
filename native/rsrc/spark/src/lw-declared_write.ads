with Lw.Rows;             use Lw.Rows;
with Lw.Store;            use Lw.Store;
with Lw.Types;            use Lw.Types;
with Lw.Type_Write;       use Lw.Type_Write;
with Lw.Declared_Layouts; use Lw.Declared_Layouts;

package Lw.Declared_Write with
  Pure,
  Always_Terminates
is

   function Sources (Store : Bytes; Where : Lw.Words) return Boolean is (Laid_Out (Store'Length, Where));

   procedure Put_Int (Target : in out Bytes; S : in out Sink; C : Coding; Value : U32) with
     Pre  => S.Pos in 0 .. Pos_Cap,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing;

   procedure Put_Zeros (Target : in out Bytes; S : in out Sink; N : Big) with
     Pre  => S.Pos in 0 .. Pos_Cap,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing;

   function Row_Image_Of
     (Child : Table_Id; Row : Big; Words : Word_Table; Texts : Text_Table; Store : Bytes; Where : Lw.Words)
      return Row_Image
   with Pre => Sources (Store, Where);

   function Has_Row (Child : Table_Id; Row : Big; Words : Word_Table; Texts : Text_Table; Where : Lw.Words) return Boolean
   is
     (Row >= 0
      and then (case Child is
                  when T_Word => Row < Words'Length,
                  when T_Text => Row < Texts'Length,
                  when Stored => Row < Count (Where, Child),
                  when others => False))
   with Pre => Where'Length >= Where_Len;

   procedure Write
     (L      : Layout;
      T      : Table_Id;
      Image  : Row_Image;
      Pool   : Bytes;
      Words  : Word_Table;
      Texts  : Text_Table;
      Store  : Bytes;
      Where  : Lw.Words;
      Base   : Big;
      Target : in out Bytes;
      Marks  : in out Extent_Table;
      S      : in out Sink)
   with
     Pre  => Sound (S, Marks) and then Sources (Store, Where),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording;

   procedure Element
     (L      : Layout;
      Child  : Table_Id;
      Row    : Big;
      Pool   : Bytes;
      Words  : Word_Table;
      Texts  : Text_Table;
      Store  : Bytes;
      Where  : Lw.Words;
      Base   : Big;
      Target : in out Bytes;
      Marks  : in out Extent_Table;
      S      : in out Sink)
   with
     Pre  => Sound (S, Marks) and then Sources (Store, Where),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording;

end Lw.Declared_Write;
