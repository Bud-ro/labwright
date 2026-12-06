with Lw.Table_Rows; use Lw.Table_Rows;

package Lw.Constant_Codes with
  Pure,
  Always_Terminates
is

   type Constant_Kind is (Undecoded, Integer_Kind, Float_Kind, Boolean_Kind, Text_Kind, Path_Kind, Array_Kind,
                          Cluster_Kind, Refnum_Kind, Timestamp_Kind);

   function Code (K : Constant_Kind) return U8 is (U8 (Constant_Kind'Pos (K)));

   type Value_Code is
     (I8_Code, I16_Code, I32_Code, I64_Code, U8_Code, U16_Code, U32_Code, U64_Code, Sgl_Code, Dbl_Code, Enum_U8_Code,
      Enum_U16_Code, Enum_U32_Code, Boolean_Code, String_Code, Path_Code, Array_Code, Cluster_Code, Measure_Code,
      Refnum_Code, Void_Code);

   function Value_Of (C : Value_Code) return U8 is
     (case C is
        when I8_Code       => 16#01#,
        when I16_Code      => 16#02#,
        when I32_Code      => 16#03#,
        when I64_Code      => 16#04#,
        when U8_Code       => 16#05#,
        when U16_Code      => 16#06#,
        when U32_Code      => 16#07#,
        when U64_Code      => 16#08#,
        when Sgl_Code      => 16#09#,
        when Dbl_Code      => 16#0a#,
        when Enum_U8_Code  => 16#15#,
        when Enum_U16_Code => 16#16#,
        when Enum_U32_Code => 16#17#,
        when Boolean_Code  => 16#21#,
        when String_Code   => 16#30#,
        when Path_Code     => 16#32#,
        when Array_Code    => 16#40#,
        when Cluster_Code  => 16#50#,
        when Measure_Code  => 16#54#,
        when Refnum_Code   => 16#70#,
        when Void_Code     => 16#00#);

   function Is_Code (Raw : U8; C : Value_Code) return Boolean is (Raw = Value_Of (C));

   subtype Scalar_Size is Big range 0 .. 8;

   function Size_Of (Raw : U8) return Scalar_Size is
     (if Is_Code (Raw, I8_Code) or else Is_Code (Raw, U8_Code) or else Is_Code (Raw, Enum_U8_Code) then 1
      elsif Is_Code (Raw, I16_Code) or else Is_Code (Raw, U16_Code) or else Is_Code (Raw, Enum_U16_Code) then 2
      elsif Is_Code (Raw, I32_Code) or else Is_Code (Raw, U32_Code) or else Is_Code (Raw, Enum_U32_Code)
        or else Is_Code (Raw, Sgl_Code) then 4
      elsif Is_Code (Raw, I64_Code) or else Is_Code (Raw, U64_Code) or else Is_Code (Raw, Dbl_Code) then 8
      else 0);

   function Signed_Code (Raw : U8) return Boolean is
     (Is_Code (Raw, I8_Code) or else Is_Code (Raw, I16_Code) or else Is_Code (Raw, I32_Code)
      or else Is_Code (Raw, I64_Code));

   type Type_Shape is (Array_Shape, Cluster_Shape, Function_Shape, Refnum_Shape, Typedef_Shape);

   function Shape_Value (S : Type_Shape) return U8 is
     (case S is
        when Array_Shape    => 4,
        when Cluster_Shape  => 5,
        when Function_Shape => 6,
        when Refnum_Shape   => 8,
        when Typedef_Shape  => 10);

   Time_Stamp_Flavour : constant U32 := 6;

   function Flattens_As_Word (Kind : U32) return Boolean is
     (Kind mod 2 ** 16 not in 16#0b# | 16#0e# | 16#0f# | 16#15# | 16#1d# | 16#1e#);

   type Number is record
      Is_Float : Boolean;
      Int      : I64;
      Bits     : F64_Bits;
   end record;

   Exponent_Mask : constant F64_Bits := 16#7ff0_0000_0000_0000#;
   Sign_Bit : constant F64_Bits := 16#8000_0000_0000_0000#;

   function Finite (Bits : F64_Bits) return Boolean is ((Bits and Exponent_Mask) /= Exponent_Mask);

   function To_I64 (V : U64) return I64 is
     (if V < 2 ** 63 then I64 (V) else I64'First + I64 (V - 2 ** 63));

   function Widened (Bits : U32) return F64_Bits;

end Lw.Constant_Codes;
