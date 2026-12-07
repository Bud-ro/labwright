with Lw.Rows;  use Lw.Rows;
with Lw.Store; use Lw.Store;

package Lw.Row_Places with
  Pure,
  Always_Terminates
is

   type Place is record
      Offset : Big;
      Size   : Big;
   end record;

   type Place_List is array (Natural range <>) of Place;

   Max_Places : constant := 32;

   subtype Place_Count is Natural range 0 .. Max_Places;

   type Place_Array is array (Natural range 0 .. Max_Places - 1) of Place;

   type Place_Desc is record
      Count : Place_Count;
      Items : Place_Array;
   end record;

   function Pack (L : Place_List) return Place_Desc with
     Pre => L'Length <= Max_Places and then L'First = 0;

   function Places (T : Table_Id) return Place_Desc;

   function Readable (P : Place) return Boolean is (P.Size in 1 .. Word_Size and then Fits (Max_Row, P.Offset, P.Size));

   function Get (Image : Row_Image; P : Place) return U32 with
     Pre => Readable (P);

   procedure Set (Image : in out Row_Image; P : Place; Value : U32) with
     Pre => Readable (P);

   function Word_At (Offset : Big) return Place is ((Offset, Word_Size));

   function Get_Span (Image : Row_Image; Offset : Big) return Span is
     ((First => Get (Image, Word_At (Offset)), Len => Get (Image, Word_At (Offset + Word_Size))))
   with Pre => Fits (Max_Row, Offset, Span_Size);

   procedure Set_Span (Image : in out Row_Image; Offset : Big; Value : Span) with
     Pre => Fits (Max_Row, Offset, Span_Size);

end Lw.Row_Places;
