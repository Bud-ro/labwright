with Lw.Rows; use Lw.Rows;

package Lw.Store with
  Pure,
  Always_Terminates
is

   subtype Stored is Table_Id range T_Data_Space .. T_Text_Record;

   subtype Declared_Head is Table_Id range T_Text_Block .. T_Text_Record;

   function Is_Stored_Head (Body_Table : U16) return Boolean is
     (Body_Table = Code (T_Link_List) or else Body_Table = Code (T_Data_Space)
      or else (Body_Table in Code (Declared_Head'First) .. Code (Declared_Head'Last)
               and then Table_Id'Val (Body_Table) not in T_Number_Record | T_Font | T_Picture_Chunk | T_Code_Region | T_Code_Import
                 | T_Code_Fixup | T_Tag_Entry | T_Icon_Edit | T_Icon_Layer | T_Metafile_Record));

   Max_Row : constant := 136;

   Word_Size : constant := 4;

   Span_Size : constant := 2 * Word_Size;

   subtype Row_Image is Byte_Array (0 .. Max_Row - 1);

   Blank : constant Row_Image := [others => 0];

   subtype Row_Bytes is Big range 1 .. Max_Row;

   type Size_Table is array (Stored) of Row_Bytes;

   Row_Size : constant Size_Table :=
     [T_Data_Space => 20, T_Data_Slot => 20, T_Link_List => 44, T_Link => 12, T_Link_Part => 28,
      T_Text_Block => 48, T_Number_Block => 36, T_Number_Record => 12, T_Digest => 44, T_Version => 36, T_Save_Record => 136,
      T_History => 44, T_Font_Table => 28, T_Font => 24, T_Type_Ref => 24, T_Icon => 16, T_Image => 64,
      T_Picture => 64, T_Picture_Chunk => 12, T_Code => 100, T_Code_Region => 20, T_Code_Import => 12, T_Code_Fixup => 12, T_Tag_Store => 36, T_Tag_Entry => 24, T_Variant => 56, T_Icon_Edit => 88, T_Icon_Layer => 84, T_Print => 104,
      T_Metafile => 104, T_Metafile_Record => 36, T_Text_Record => 84];

   type Where_Field is (Region, Capacity, Filled);

   Where_Fields : constant := 3;

   Where_Len : constant := (Stored'Pos (Stored'Last) - Stored'Pos (Stored'First) + 1) * Where_Fields;

   function Slot (T : Stored; F : Where_Field) return Big is
     ((Stored'Pos (T) - Stored'Pos (Stored'First)) * Where_Fields + Where_Field'Pos (F));

   type Extent_Of is record
      First : Length;
      Cap   : Length;
      Count : Length;
      Stop  : Big;
   end record;

   type Region_Map is array (Stored) of Extent_Of;

   function Placed (Room : Big; E : Extent_Of) return Boolean is
     (E.Count <= E.Cap and then E.First <= E.Stop and then E.Stop <= Room);

   function Cap (Where : Region_Map; T : Stored) return Length is (Where (T).Cap);

   function Count (Where : Region_Map; T : Stored) return Length is (Where (T).Count);

   function Has_Room (Where : Region_Map; T : Stored) return Boolean is (Count (Where, T) < Cap (Where, T));

   function Row_At (Where : Region_Map; T : Stored; R : Length) return Big is (Where (T).First + R * Row_Size (T));

   function Load (Store : Byte_Array; Where : Region_Map; T : Stored; R : Big) return Row_Image with
     Pre => R in 0 .. U32_Last;

   procedure Save (Store : in out Byte_Array; Where : Region_Map; T : Stored; R : Big; Image : Row_Image) with
     Pre => R in 0 .. U32_Last;

   procedure Append (Store : in out Byte_Array; Where : in out Region_Map; T : Stored; Image : Row_Image; Ok : out Boolean) with
     Post => (for all U in Stored => (if U /= T then Where (U) = Where'Old (U)))
       and then Count (Where, T) = Count (Where'Old, T) + (if Ok then 1 else 0);

   procedure Truncate (Where : in out Region_Map; T : Stored; To : Big) with
     Pre  => To in 0 .. Count (Where, T),
     Post => Count (Where, T) = To and then (for all U in Stored => (if U /= T then Where (U) = Where'Old (U)));

   procedure From_Words (W : U32_Array; Room : Big; Where : out Region_Map; Ok : out Boolean) with
     Pre  => W'First = 0 and then W'Length >= Where_Len,
     Post => (if Ok then (for all T in Stored => Placed (Room, Where (T))));

   procedure Counts_To_Words (Where : Region_Map; W : in out U32_Array) with
     Pre => W'First = 0 and then W'Length >= Where_Len;

end Lw.Store;
