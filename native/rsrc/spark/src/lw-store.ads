with Lw.Rows;       use Lw.Rows;
with Lw.Table_Rows; use Lw.Table_Rows;

package Lw.Store with
  Pure,
  Always_Terminates
is

   subtype Stored is Table_Id range T_Data_Space .. T_Directory_Entry;

   subtype Declared_Head is Table_Id range T_Text_Block .. T_Directory_Entry;

   function Is_Stored_Head (Body_Table : U16) return Boolean is
     (Body_Table = Code (T_Link_List) or else Body_Table = Code (T_Data_Space)
      or else (Body_Table in Code (Declared_Head'First) .. Code (Declared_Head'Last)
               and then Table_Id'Val (Body_Table) not in T_Number_Record | T_Font | T_Picture_Chunk | T_Code_Region | T_Code_Import
                 | T_Code_Fixup | T_Tag_Entry | T_Icon_Edit | T_Icon_Layer | T_Metafile_Record | T_Directory_Entry));

   Max_Row : constant := 136;

   Word_Size : constant := 4;

   Span_Size : constant := 2 * Word_Size;

   subtype Row_Image is Byte_Array (0 .. Max_Row - 1);

   Blank : constant Row_Image := [others => 0];

   subtype Row_Bytes is Big range 1 .. Max_Row;

   function Row_Size (T : Stored) return Row_Bytes is
     (case T is
        when T_Data_Space      => Data_Space_Row'Size / U8'Size,
        when T_Data_Slot       => Data_Slot_Row'Size / U8'Size,
        when T_Link_List       => Link_List_Row'Size / U8'Size,
        when T_Link            => Link_Row'Size / U8'Size,
        when T_Link_Part       => Link_Part_Row'Size / U8'Size,
        when T_Text_Block      => Text_Block_Row'Size / U8'Size,
        when T_Number_Block    => Number_Block_Row'Size / U8'Size,
        when T_Number_Record   => Number_Record_Row'Size / U8'Size,
        when T_Digest          => Digest_Row'Size / U8'Size,
        when T_Version         => Version_Row'Size / U8'Size,
        when T_Save_Record     => Save_Record_Row'Size / U8'Size,
        when T_History         => History_Row'Size / U8'Size,
        when T_Font_Table      => Font_Table_Row'Size / U8'Size,
        when T_Font            => Font_Row'Size / U8'Size,
        when T_Type_Ref        => Type_Ref_Row'Size / U8'Size,
        when T_Icon            => Icon_Row'Size / U8'Size,
        when T_Image           => Image_Row'Size / U8'Size,
        when T_Picture         => Picture_Row'Size / U8'Size,
        when T_Picture_Chunk   => Picture_Chunk_Row'Size / U8'Size,
        when T_Code            => Code_Row'Size / U8'Size,
        when T_Code_Region     => Code_Region_Row'Size / U8'Size,
        when T_Code_Import     => Code_Import_Row'Size / U8'Size,
        when T_Code_Fixup      => Code_Fixup_Row'Size / U8'Size,
        when T_Tag_Store       => Tag_Store_Row'Size / U8'Size,
        when T_Tag_Entry       => Tag_Entry_Row'Size / U8'Size,
        when T_Variant         => Variant_Row'Size / U8'Size,
        when T_Icon_Edit       => Icon_Edit_Row'Size / U8'Size,
        when T_Icon_Layer      => Icon_Layer_Row'Size / U8'Size,
        when T_Print           => Print_Row'Size / U8'Size,
        when T_Metafile        => Metafile_Row'Size / U8'Size,
        when T_Metafile_Record => Metafile_Record_Row'Size / U8'Size,
        when T_Text_Record     => Text_Record_Row'Size / U8'Size,
        when T_C_Heap          => C_Heap_Row'Size / U8'Size,
        when T_Directory       => Directory_Row'Size / U8'Size,
        when T_Directory_Entry => Directory_Entry_Row'Size / U8'Size);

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
